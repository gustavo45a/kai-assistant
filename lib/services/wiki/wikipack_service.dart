import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../orchestrator/web_search_service.dart' show WebSource;
import '../storage_service.dart';
import 'wiki_search.dart';

/// Una parte del paquete (cada parte pesa menos de 2 GB, el límite de una release de GitHub).
class WikiPackPart {
  final String name;
  final int size;
  final String sha256;
  const WikiPackPart(this.name, this.size, this.sha256);
}

/// Descripción del paquete publicado (`wikipack_es.json` de la release `wikipack-es`).
class WikiPackManifest {
  final int
      version; // identifica la construcción; si cambia, se vuelve a descargar entero
  final int articles;
  final String built;
  final String source;
  final List<WikiPackPart> parts;
  const WikiPackManifest(
      this.version, this.articles, this.built, this.source, this.parts);

  int get totalBytes => parts.fold(0, (a, p) => a + p.size);

  factory WikiPackManifest.fromJson(Map<String, dynamic> j) => WikiPackManifest(
        (j['version'] as num).toInt(),
        (j['articles'] as num).toInt(),
        (j['built'] ?? '').toString(),
        (j['source'] ?? '').toString(),
        [
          for (final p in (j['parts'] as List))
            WikiPackPart(p['name'] as String, (p['size'] as num).toInt(),
                (p['sha256'] ?? '').toString()),
        ],
      );
}

enum WikiPackState { unknown, notInstalled, downloading, installed }

/// Wikipedia sin conexión: descarga del paquete, estado y consultas. El paquete es una base SQLite con un
/// índice de búsqueda (FTS5) y el texto de los artículos comprimido (ver scripts/wikipack).
class WikiPackService extends ChangeNotifier {
  static final WikiPackService instance = WikiPackService();
  WikiPackService();

  static const String baseUrl =
      'https://github.com/gustavo45a/kai-assistant/releases/download/wikipack-es';
  static const String manifestName = 'wikipack_es.json';
  static const String dbRelative = 'wikipack/wikipack_es.db';
  static const String keyVersion = 'wikipack_version';
  static const String keyDone = 'wikipack_done_parts';

  WikiPackState _state = WikiPackState.unknown;
  double _progress = 0;
  String? _error;
  Map<String, String>? _meta;
  String? _path;
  CancelToken? _cancel;

  WikiPackState get state => _state;
  double get progress => _progress;
  String? get error => _error;
  int get articles => int.tryParse(_meta?['articles'] ?? '') ?? 0;
  String get built => _meta?['built'] ?? '';
  bool get installed => _state == WikiPackState.installed;

  /// Ruta del paquete instalado (interno o tarjeta SD) o null.
  Future<String?> findInstalled() =>
      StorageService.instance.find(dbRelative, minBytes: 1000000);

  /// Mira si hay un paquete instalado y válido. Llamar al abrir la app o el panel.
  Future<void> refresh() async {
    if (_state == WikiPackState.downloading) return;
    final p = await findInstalled();
    if (p != null) {
      final meta = await Isolate.run(() => WikiSearch.readMeta(p));
      if (meta != null) {
        _path = p;
        _meta = meta;
        _state = WikiPackState.installed;
        notifyListeners();
        return;
      }
    }
    _path = null;
    _meta = null;
    _state = WikiPackState.notInstalled;
    notifyListeners();
  }

  Future<WikiPackManifest> fetchManifest({Dio? dio}) async {
    final r = await (dio ?? Dio()).get<String>('$baseUrl/$manifestName',
        options: Options(
            responseType: ResponseType.plain,
            receiveTimeout: const Duration(seconds: 20)));
    return WikiPackManifest.fromJson(
        jsonDecode(r.data!) as Map<String, dynamic>);
  }

  /// Busca en el paquete. Devuelve [] si no hay paquete, no hay resultados o tarda demasiado.
  Future<List<WebSource>> lookup(String question, {int limit = 3}) async {
    final p = _path;
    if (_state != WikiPackState.installed || p == null) return const [];
    try {
      return await Isolate.run(
              () => WikiSearch.searchSync(p, question, limit: limit))
          .timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('WikiPackService.lookup: $e');
      return const [];
    }
  }

  /// Descarga el paquete parte por parte (se reanuda si se corta) y lo instala. Cada parte se verifica
  /// (tamaño y SHA-256) antes de unirla al archivo final.
  Future<void> download({Dio? dio}) async {
    if (_state == WikiPackState.downloading) return;
    final client = dio ?? Dio();
    _state = WikiPackState.downloading;
    _progress = 0;
    _error = null;
    _cancel = CancelToken();
    notifyListeners();
    try {
      final manifest = await fetchManifest(dio: client);
      final prefs = await SharedPreferences.getInstance();
      final finalPath = await StorageService.instance.pathForNew(dbRelative);
      final building = File('$finalPath.part');
      if (prefs.getInt(keyVersion) != manifest.version) {
        // Otra construcción distinta a la que se había empezado: se parte de cero.
        if (await building.exists()) await building.delete();
        await prefs.setInt(keyVersion, manifest.version);
        await prefs.setInt(keyDone, 0);
      }
      var done = prefs.getInt(keyDone) ?? 0;
      var offset = manifest.parts.take(done).fold(0, (a, p) => a + p.size);
      if (!await building.exists() || await building.length() < offset) {
        done = 0;
        offset = 0;
        await building.writeAsBytes(const []);
      }
      final raf = await building.open(mode: FileMode.append);
      try {
        await raf
            .truncate(offset); // lo que haya de una parte a medias se descarta
      } finally {
        await raf.close();
      }
      final total = manifest.totalBytes;
      for (var i = done; i < manifest.parts.length; i++) {
        final part = manifest.parts[i];
        final tmp = File('$finalPath.tmp');
        if (await tmp.exists()) await tmp.delete();
        final base = offset;
        await client.download('$baseUrl/${part.name}', tmp.path,
            cancelToken: _cancel, onReceiveProgress: (r, t) {
          _progress = ((base + r) / total).clamp(0.0, 1.0);
          notifyListeners();
        });
        if (await tmp.length() != part.size)
          throw Exception('La parte ${part.name} llegó incompleta.');
        if (part.sha256.isNotEmpty) {
          final digest = await sha256.bind(tmp.openRead()).first;
          if (digest.toString() != part.sha256)
            throw Exception(
                'La parte ${part.name} está dañada. Vuelve a intentarlo.');
        }
        final sink = building.openWrite(mode: FileMode.append);
        await sink.addStream(tmp.openRead());
        await sink.close();
        await tmp.delete();
        offset += part.size;
        await prefs.setInt(keyDone, i + 1);
      }
      final finalFile = File(finalPath);
      if (await finalFile.exists()) await finalFile.delete();
      await building.rename(finalPath);
      if (await Isolate.run(() => WikiSearch.readMeta(finalPath)) == null) {
        await finalFile.delete();
        await prefs.setInt(keyDone, 0);
        throw Exception('El paquete descargado no es válido.');
      }
      await prefs.setInt(keyDone, 0);
      _state = WikiPackState.unknown;
      await refresh();
    } catch (e) {
      final cancelled = e is DioException && CancelToken.isCancel(e);
      _error = cancelled
          ? null
          : (e is DioException
              ? 'No se pudo descargar. Revisa tu conexión: se reanuda donde quedó.'
              : e.toString());
      _state = WikiPackState.notInstalled;
      notifyListeners();
    } finally {
      _cancel = null;
    }
  }

  void cancelDownload() => _cancel?.cancel();

  Future<void> delete() async {
    cancelDownload();
    final p = _path ?? await findInstalled();
    for (final path in [
      if (p != null) p,
      if (p != null) '$p.part',
      if (p != null) '$p.tmp'
    ]) {
      try {
        final f = File(path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(keyDone, 0);
    _path = null;
    _meta = null;
    _state = WikiPackState.notInstalled;
    notifyListeners();
  }
}
