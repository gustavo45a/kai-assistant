import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Parámetros de muestreo que se envían al motor Z.
class ZSampling {
  final double temperature;
  final int topK;
  final double topP;
  final double repeatPenalty;
  final int maxTokens;

  const ZSampling(
      {this.temperature = 0.7,
      this.topK = 40,
      this.topP = 0.9,
      this.repeatPenalty = 1.1,
      this.maxTokens = 256});
}

/// Acceso al motor de inferencia Z (librería nativa propia). En compilaciones sin el motor
/// [isAvailable] es false y la app usa llama.cpp.
class ZEngineService {
  static final ZEngineService instance = ZEngineService();

  ZEngineService();

  static const MethodChannel _method = MethodChannel('kai/zengine');
  static const EventChannel _tokens = EventChannel('kai/zengine_tokens');

  bool? _available;
  int? _kind;
  String? _loadedPath;

  /// Ruta del modelo cargado en el motor, o null.
  String? get loadedPath => _loadedPath;

  Future<bool> isAvailable() async {
    final cached = _available;
    if (cached != null) return cached;
    try {
      _available = (await _method.invokeMethod<bool>('available')) ?? false;
    } on MissingPluginException {
      _available = false;
    } catch (e) {
      debugPrint('ZEngineService.isAvailable: $e');
      _available = false;
    }
    return _available!;
  }

  /// 0: sin motor; 1: motor anterior (solo ChatML/Qwen); 2: motor portable (Llama, Qwen, DeepSeek).
  Future<int> kind() async {
    final cached = _kind;
    if (cached != null) return cached;
    if (!await isAvailable()) return _kind = 0;
    try {
      _kind = (await _method.invokeMethod<int>('kind')) ?? 1;
    } catch (_) {
      _kind = 1;
    }
    return _kind!;
  }

  /// Carga un modelo GGUF. Devuelve false si el motor no lo soporta (la app usará llama.cpp).
  Future<bool> load(String path, {int threads = 4, int contextSize = 0}) async {
    if (!await isAvailable()) return false;
    if (_loadedPath == path) return true;
    try {
      final ok = (await _method.invokeMethod<bool>('load', {
            'path': path,
            'threads': threads,
            'contextSize': contextSize
          })) ??
          false;
      _loadedPath = ok ? path : null;
      return ok;
    } catch (e) {
      debugPrint('ZEngineService.load: $e');
      _loadedPath = null;
      return false;
    }
  }

  /// Genera texto en streaming. Cancelar la suscripción detiene el motor.
  Stream<String> generate(String prompt, ZSampling s) {
    return _tokens.receiveBroadcastStream({
      'prompt': prompt,
      'temperature': s.temperature,
      'topK': s.topK,
      'topP': s.topP,
      'repeatPenalty': s.repeatPenalty,
      'maxTokens': s.maxTokens,
    }).map((e) => e as String);
  }

  Future<void> stop() async {
    try {
      await _method.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<void> free() async {
    _loadedPath = null;
    try {
      await _method.invokeMethod<void>('free');
    } catch (_) {}
  }
}
