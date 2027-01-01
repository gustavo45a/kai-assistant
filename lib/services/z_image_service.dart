import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'storage_service.dart';

/// Un archivo del modelo de imágenes (SD-Turbo, de Hugging Face).
class ZImageFile {
  final String path; // relativo a la carpeta del modelo
  final int bytes; // tamaño aproximado, para la barra de progreso
  const ZImageFile(this.path, this.bytes);

  String get url =>
      'https://huggingface.co/stabilityai/sd-turbo/resolve/main/$path';
}

/// Avance de una generación.
class ZImageProgress {
  final int step;
  final int total;
  final String message;
  const ZImageProgress(this.step, this.total, this.message);
  double get fraction => total <= 0 ? 0 : (step / total).clamp(0.0, 1.0);
}

/// Generación de imágenes con el motor Z (SD-Turbo), 100 % local. En compilaciones sin Z Imagen
/// [isAvailable] es false.
class ZImageService {
  static final ZImageService instance = ZImageService();
  ZImageService();

  static const MethodChannel _method = MethodChannel('hub/zimage');
  static const EventChannel _progress = EventChannel('hub/zimage_progress');

  /// Archivos que necesita el motor (fp16). Suman ~2,6 GB.
  static const List<ZImageFile> files = [
    ZImageFile('tokenizer/vocab.json', 1059962),
    ZImageFile('tokenizer/merges.txt', 524619),
    ZImageFile('text_encoder/model.fp16.safetensors', 680820392),
    ZImageFile('vae/diffusion_pytorch_model.fp16.safetensors', 167335342),
    ZImageFile('unet/diffusion_pytorch_model.fp16.safetensors', 1731904736),
  ];
  static int get totalBytes => files.fold(0, (a, f) => a + f.bytes);

  bool? _available;
  bool _loaded = false;
  bool _busy = false;
  bool get busy => _busy;

  Future<bool> isAvailable() async {
    final c = _available;
    if (c != null) return c;
    try {
      _available = (await _method.invokeMethod<bool>('available')) ?? false;
    } on MissingPluginException {
      _available = false;
    } catch (e) {
      debugPrint('ZImageService.isAvailable: $e');
      _available = false;
    }
    return _available!;
  }

  /// Carpeta del modelo: donde ya esté instalado (interno o tarjeta SD) o, si no, la ubicación elegida.
  Future<Directory> modelDir() async {
    const rel = 'zimage/sd-turbo';
    final existing = await StorageService.instance.find(
        '$rel/unet/diffusion_pytorch_model.fp16.safetensors',
        minBytes: 1000000);
    final String path;
    if (existing != null) {
      path = existing.substring(
          0,
          existing.length -
              '/unet/diffusion_pytorch_model.fp16.safetensors'.length);
    } else {
      path = (await StorageService.instance.pathForNew('$rel/.dir'))
          .replaceFirst('/.dir', '');
    }
    final d = Directory(path);
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<Directory> outputDir() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/zimage/salidas');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// ¿Están todos los archivos del modelo descargados completos?
  Future<bool> isInstalled() async {
    final dir = await modelDir();
    for (final f in files) {
      final file = File('${dir.path}/${f.path}');
      if (!await file.exists()) return false;
      // El tamaño real puede variar por poco; basta con que no esté truncado.
      if (await file.length() < f.bytes * 0.98) return false;
    }
    return true;
  }

  /// Descarga lo que falte. [onProgress] recibe 0..1 del total. Reanuda archivo a archivo.
  Future<void> download(void Function(double) onProgress,
      {CancelToken? cancel}) async {
    final dir = await modelDir();
    final total = totalBytes;
    var done = 0;
    for (final f in files) {
      final target = File('${dir.path}/${f.path}');
      if (await target.exists() && await target.length() >= f.bytes * 0.98) {
        done += f.bytes;
        onProgress(done / total);
        continue;
      }
      await target.parent.create(recursive: true);
      final part = '${target.path}.part';
      final base = done;
      await Dio().download(
        f.url,
        part,
        cancelToken: cancel,
        onReceiveProgress: (r, t) => onProgress((base + r) / total),
      );
      await File(part).rename(target.path);
      done += f.bytes;
      onProgress(done / total);
    }
  }

  Future<void> deleteModel() async {
    await free();
    final dir = await modelDir();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<bool> load({int threads = 4}) async {
    if (_loaded) return true;
    if (!await isAvailable()) return false;
    final dir = await modelDir();
    try {
      _loaded = (await _method.invokeMethod<bool>(
              'load', {'dir': dir.path, 'threads': threads})) ??
          false;
    } catch (e) {
      debugPrint('ZImageService.load: $e');
      _loaded = false;
    }
    return _loaded;
  }

  /// Genera una imagen (el texto va en inglés; la pantalla se encarga de traducirlo). Devuelve la ruta
  /// del PNG, o null si se canceló o falló. [size] múltiplo de 64: 256 (rápido) … 512 (nativo).
  Future<String?> generate(
    String englishPrompt, {
    int size = 384,
    int steps = 1,
    int? seed,
    void Function(ZImageProgress)? onProgress,
    int threads = 4,
  }) async {
    if (_busy) return null;
    _busy = true;
    StreamSubscription? sub;
    try {
      if (!await load(threads: threads)) return null;
      sub = _progress.receiveBroadcastStream().listen((e) {
        final m = Map<Object?, Object?>.from(e as Map);
        onProgress?.call(ZImageProgress(
            m['step'] as int, m['total'] as int, m['message'] as String));
      });
      final out = await outputDir();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final path = '${out.path}/img_$stamp.png';
      final res = await _method.invokeMethod<String>('generate', {
        'prompt': englishPrompt,
        'size': size,
        'steps': steps,
        'seed': seed ?? stamp,
        'out': path,
      });
      return res;
    } catch (e) {
      debugPrint('ZImageService.generate: $e');
      return null;
    } finally {
      await sub?.cancel();
      _busy = false;
    }
  }

  Future<void> cancel() async {
    try {
      await _method.invokeMethod<void>('cancel');
    } catch (_) {}
  }

  Future<void> free() async {
    _loaded = false;
    try {
      await _method.invokeMethod<void>('free');
    } catch (_) {}
  }
}
