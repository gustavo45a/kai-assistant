import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cuándo Vantablack Hub puede consultar internet.
enum WebSearchMode {
  /// Nunca: todo se queda en el dispositivo.
  off,

  /// Solo cuando lo pides o el tema lo exige (noticias, clima, precios, versiones…).
  auto,

  /// En cada mensaje.
  always,
}

extension WebSearchModeInfo on WebSearchMode {
  String get label {
    switch (this) {
      case WebSearchMode.off:
        return 'Apagada';
      case WebSearchMode.auto:
        return 'Automática';
      case WebSearchMode.always:
        return 'Siempre';
    }
  }

  String get description {
    switch (this) {
      case WebSearchMode.off:
        return 'Vantablack Hub responde solo con lo que sabe. Nada sale de tu dispositivo.';
      case WebSearchMode.auto:
        return 'Busca cuando lo pides o cuando el tema necesita datos actuales.';
      case WebSearchMode.always:
        return 'Busca en internet para cada pregunta.';
    }
  }
}

/// Motor de inferencia.
enum EngineMode {
  /// Motor Z cuando el modelo lo soporta; si no, llama.cpp.
  auto,

  /// Siempre llama.cpp.
  llama,
}

/// Preferencias del orquestador, guardadas en el dispositivo.
class OrchestratorSettings extends ChangeNotifier {
  static final OrchestratorSettings instance = OrchestratorSettings._();
  OrchestratorSettings._();

  static const String keyEnabled = 'orchestrator_enabled';
  static const String keyWebMode = 'orchestrator_web_mode';
  static const String keyEngine = 'orchestrator_engine';
  static const String keyVerify = 'orchestrator_verify';
  static const String keyDebate = 'orchestrator_debate';
  static const String keyWiki = 'orchestrator_wiki';
  static const String keyGpu = 'orchestrator_gpu';

  bool _enabled = true;
  WebSearchMode _webSearch = WebSearchMode.auto;
  EngineMode _engine = EngineMode.auto;
  bool _verify = false;
  bool _debate = false;
  bool _wiki = true;
  bool _gpu = true;
  bool _loaded = false;

  /// Elegir automáticamente el modelo especialista según el mensaje.
  bool get enabled => _enabled;
  WebSearchMode get webSearch => _webSearch;
  EngineMode get engine => _engine;

  /// Autoverificación: la respuesta se revisa una vez más antes de mostrarse (más precisa, más lenta).
  bool get verify => _verify;

  /// Debate en código y razonamiento: un crítico ataca la respuesta antes de entregarla.
  bool get debate => _debate;

  /// Usar la Wikipedia sin conexión (si hay paquete instalado) para responder preguntas de datos.
  bool get wiki => _wiki;

  /// PC: usar la tarjeta gráfica (VRAM) para el modelo. Si no está disponible, se usa la CPU.
  bool get gpu => _gpu;

  Future<void> init() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(keyEnabled) ?? true;
      _verify = prefs.getBool(keyVerify) ?? false;
      _debate = prefs.getBool(keyDebate) ?? false;
      _wiki = prefs.getBool(keyWiki) ?? true;
      _gpu = prefs.getBool(keyGpu) ?? true;
      final engineName = prefs.getString(keyEngine);
      _engine = EngineMode.values.firstWhere((m) => m.name == engineName,
          orElse: () => EngineMode.auto);
      final name = prefs.getString(keyWebMode);
      _webSearch = WebSearchMode.values
          .firstWhere((m) => m.name == name, orElse: () => WebSearchMode.auto);
    } catch (e) {
      debugPrint('OrchestratorSettings.init: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _enabled = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyEnabled, value);
  }

  Future<void> setVerify(bool value) async {
    _verify = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyVerify, value);
  }

  Future<void> setDebate(bool value) async {
    _debate = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyDebate, value);
  }

  Future<void> setWiki(bool value) async {
    _wiki = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyWiki, value);
  }

  Future<void> setGpu(bool value) async {
    _gpu = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyGpu, value);
  }

  Future<void> setEngine(EngineMode mode) async {
    _engine = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyEngine, mode.name);
  }

  Future<void> setWebSearch(WebSearchMode mode) async {
    _webSearch = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(keyWebMode, mode.name);
  }

  /// Apagada → Automática → Siempre → Apagada (para el botón del globo).
  Future<void> cycleWebSearch() {
    final next = WebSearchMode
        .values[(_webSearch.index + 1) % WebSearchMode.values.length];
    return setWebSearch(next);
  }
}
