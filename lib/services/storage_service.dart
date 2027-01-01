import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un lugar donde se pueden guardar los modelos: el almacenamiento interno o una tarjeta SD / USB.
class StorageLocation {
  final String id; // 'internal' o la ruta de la carpeta de la app en la tarjeta
  final String label;
  final String path;
  final bool removable;
  const StorageLocation(this.id, this.label, this.path, this.removable);
}

/// Dónde se guardan y se buscan los modelos (texto e imágenes). Soporta tarjetas de memoria externas:
/// usa la carpeta propia de la app en cada volumen (`Android/data/<app>/files`), que no necesita permisos.
/// Los modelos ya descargados se siguen encontrando donde estén; los nuevos van al destino elegido.
class StorageService extends ChangeNotifier {
  static final StorageService instance = StorageService();
  StorageService();

  static const String keySelected = 'storage_location';

  List<StorageLocation> _locations = const [];
  String _selectedId = 'internal';
  bool _ready = false;

  List<StorageLocation> get locations => _locations;
  bool get hasRemovable => _locations.any((l) => l.removable);

  StorageLocation get selected => _locations.firstWhere(
        (l) => l.id == _selectedId,
        orElse: () => _locations.isNotEmpty
            ? _locations.first
            : const StorageLocation(
                'internal', 'Almacenamiento interno', '', false),
      );

  /// Nombre del volumen a partir de la ruta: /storage/ABCD-1234/Android/... → ABCD-1234.
  @visibleForTesting
  static String volumeName(String path) {
    final parts = path.split('/');
    final i = parts.indexOf('storage');
    return (i >= 0 && i + 1 < parts.length) ? parts[i + 1] : path;
  }

  /// ¿Es el almacenamiento compartido interno (no extraíble)?
  @visibleForTesting
  static bool isPrimaryVolume(String path) =>
      path.startsWith('/storage/emulated/') ||
      path.startsWith('/sdcard') ||
      path.startsWith('/data/');

  Future<void> init({bool force = false}) async {
    if (_ready && !force) return;
    final found = <StorageLocation>[];
    try {
      final internal = await getApplicationDocumentsDirectory();
      found.add(StorageLocation(
          'internal', 'Almacenamiento interno', internal.path, false));
    } catch (_) {}
    try {
      final externals = await getExternalStorageDirectories();
      for (final d in externals ?? const <Directory>[]) {
        if (isPrimaryVolume(d.path))
          continue; // es el mismo disco que el interno
        if (!await _writable(d)) continue;
        found.add(StorageLocation(
            d.path, 'Tarjeta SD / USB (${volumeName(d.path)})', d.path, true));
      }
    } catch (e) {
      debugPrint('StorageService: sin almacenamiento externo ($e)');
    }
    _locations = found;
    try {
      final prefs = await SharedPreferences.getInstance();
      _selectedId = prefs.getString(keySelected) ?? 'internal';
    } catch (_) {}
    // Si la tarjeta elegida ya no está (se la quitaron), se vuelve al almacenamiento interno.
    if (!_locations.any((l) => l.id == _selectedId)) _selectedId = 'internal';
    _ready = true;
    notifyListeners();
  }

  Future<bool> _writable(Directory d) async {
    try {
      if (!await d.exists()) await d.create(recursive: true);
      final probe = File('${d.path}/.hub_probe');
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> select(String id) async {
    await init();
    if (!_locations.any((l) => l.id == id)) return;
    _selectedId = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(keySelected, id);
    } catch (_) {}
    notifyListeners();
  }

  /// Ruta donde se guardará un archivo nuevo (ubicación elegida). Crea la carpeta si hace falta.
  Future<String> pathForNew(String relative) async {
    await init();
    final file = File('${selected.path}/$relative');
    await file.parent.create(recursive: true);
    return file.path;
  }

  /// Busca un archivo en todas las ubicaciones (primero la elegida). Devuelve la ruta o null.
  Future<String?> find(String relative, {int minBytes = 1}) async {
    await init();
    final ordered = [selected, ..._locations.where((l) => l.id != selected.id)];
    for (final l in ordered) {
      try {
        final f = File('${l.path}/$relative');
        if (await f.exists() && await f.length() >= minBytes) return f.path;
      } catch (_) {}
    }
    return null;
  }
}
