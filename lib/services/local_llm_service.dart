import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:llama_flutter_android/llama_flutter_android.dart';
import '../models/agent_role.dart';
import '../models/chat_thread.dart';
import '../models/kai_persona.dart';
import '../models/prompt_template.dart';
import 'zram_memory_manager.dart';
import 'hardware_scanner.dart';
import 'device_profile.dart';

class LocalLLMService {
  static final LocalLLMService instance = LocalLLMService._internal();
  LocalLLMService._internal();

  // El plugin cierra de forma permanente sus canales en dispose(), así que para
  // cambiar de modelo se crea un controlador nuevo en lugar de reutilizar el viejo.
  LlamaController _controller = LlamaController();
  bool _isModelLoaded = false;
  bool _isGenerating = false;
  String _modelPath = '';
  String? _loadedModelId;
  PromptTemplate _template = PromptTemplate.chatml;
  int _currentContextSize = 1024;

  bool get isGenerating => _isGenerating;
  bool get isModelLoaded => _isModelLoaded;
  int get currentContextSize => _currentContextSize;
  String? get loadedModelId => _loadedModelId;
  PromptTemplate get template => _template;

  Future<void> stop() async {
    try {
      if (_isGenerating) {
        await _controller.stop();
        _isGenerating = false;
      }
    } catch (_) {}
  }

  /// Carga un modelo GGUF. [template] es el formato de prompt de su familia y
  /// [modelId] permite al orquestador saber qué modelo está en memoria.
  Future<void> initializeRealModel(
    String path, {
    int threads = 4,
    int? overrideContextSize,
    PromptTemplate template = PromptTemplate.chatml,
    String? modelId,
  }) async {
    final file = File(path);
    if (!await file.exists()) {
      throw Exception(
          "Modelo local no encontrado en el almacenamiento. Requiere descarga inicial.");
    }

    if (_isModelLoaded && _modelPath == path) {
      _template = template;
      _loadedModelId = modelId ?? _loadedModelId;
      return;
    }

    await ZRamMemoryManager.optimizeMemory(true);

    if (_isModelLoaded) {
      await stop();
      try {
        await _controller.dispose();
      } catch (_) {}
      _controller = LlamaController();
      _isModelLoaded = false;
      _loadedModelId = null;
    }

    _modelPath = path;
    // Parámetros estrictos para móviles: 4 hilos para alto rendimiento sin saturar el sistema
    final safeThreads = (threads > 0 && threads <= 4) ? threads : 4;

    // Reducción estricta de contextSize para móviles (1024 o máximo 2048)
    final hardware = await HardwareScanner.scan();
    final freeRam = (hardware['freeRamGb'] as num?)?.toDouble() ?? 4.0;
    _currentContextSize = (overrideContextSize ??
            (freeRam >= 3.5 ? DeviceProfile.instance.llmContextSize : 1024))
        .clamp(1024, 2048);

    try {
      await _controller.loadModel(
        modelPath: _modelPath,
        threads: safeThreads,
        contextSize: _currentContextSize,
      );
      _isModelLoaded = true;
      _template = template;
      _loadedModelId = modelId;
    } catch (e) {
      _isModelLoaded = false;
      throw Exception(
          "RAM insuficiente o error al alojar el modelo local con contextSize $_currentContextSize: $e");
    }
  }

  /// Libera el modelo de llama.cpp (por ejemplo, cuando otro motor toma la memoria).
  Future<void> unload() async {
    if (!_isModelLoaded) return;
    await stop();
    try {
      await _controller.dispose();
    } catch (_) {}
    _controller = LlamaController();
    _isModelLoaded = false;
    _loadedModelId = null;
    _modelPath = '';
  }

  static final RegExp _controlChars =
      RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F-\x9F]');

  /// Formato ChatML (se mantiene por compatibilidad con las pruebas y el Modo Live).
  String buildChatMLPrompt({
    required String prompt,
    required Map<String, dynamic> variables,
    List<Map<String, String>>? history,
    int? overrideContextSize,
  }) {
    return buildPrompt(
      prompt: prompt,
      variables: variables,
      history: history,
      overrideContextSize: overrideContextSize,
      template: PromptTemplate.chatml,
    );
  }

  /// Construye el prompt completo respetando el presupuesto de contexto.
  ///
  /// El contexto es muy pequeño en móviles (1024–2048 tokens), así que el orden de
  /// prioridad es: pregunta actual > fuentes de internet > historial. Si no cabe,
  /// primero se usa el prompt de sistema compacto y luego se recortan las fuentes.
  String buildPrompt({
    required String prompt,
    required Map<String, dynamic> variables,
    List<Map<String, String>>? history,
    int? overrideContextSize,
    PromptTemplate? template,
    AgentRole role = AgentRole.general,
    String? webContext,
    String? todayLabel,
  }) {
    final tpl = template ?? _template;
    final int ctxSize =
        (overrideContextSize ?? _currentContextSize).clamp(1024, 2048);
    final int reservedTokens = role.maxTokens.clamp(128, ctxSize - 320);
    final int availablePromptTokens =
        (ctxSize - reservedTokens - 64).clamp(256, 1536);
    final int maxPromptChars = (availablePromptTokens * 3.2).toInt();

    final CoreMode mode = variables['modoEstudiante'] == true
        ? CoreMode.estudiante
        : (variables['mode'] is CoreMode ? variables['mode'] : CoreMode.normal);
    final String? username = variables['username'] as String?;
    final List<String>? learnedMemories =
        variables['memoriaAprendida'] as List<String>?;

    String buildSystem(bool compact) => KaiPersona.buildSystemPrompt(
          mode: mode,
          username: username,
          learnedMemories: learnedMemories,
          maxPromptChars: maxPromptChars,
          compact: compact,
          roleInstructions: role.instructions,
        );

    String cleanPrompt = prompt.replaceAll(_controlChars, '').trim();
    final int userPromptMaxChars = (maxPromptChars * 0.55).toInt();
    if (cleanPrompt.length > userPromptMaxChars) {
      cleanPrompt =
          "${cleanPrompt.substring(0, userPromptMaxChars)}\n[...contenido truncado por límite de contexto...]";
    }

    // Instrucciones de las fuentes junto a la pregunta: los modelos pequeños las atienden mejor así.
    String web = (webContext ?? '').trim();
    String userTurn(String context) {
      if (context.isEmpty) return cleanPrompt;
      final date = (todayLabel != null && todayLabel.isNotEmpty)
          ? 'Fecha de hoy: $todayLabel.\n'
          : '';
      return '$date'
          'Responde usando las FUENTES de internet y cítalas como [1], [2]. '
          'Si las fuentes no alcanzan para responder, dilo con claridad.\n\n'
          'FUENTES:\n$context\n\nPREGUNTA: $cleanPrompt';
    }

    var compact = ctxSize <= 1024 || role == AgentRole.quick;
    var system = buildSystem(compact);
    var turn = userTurn(web);
    const overhead = 120; // marcas de la plantilla
    var historyBudget = maxPromptChars - system.length - turn.length - overhead;

    if (historyBudget < 0 && !compact) {
      compact = true;
      system = buildSystem(true);
      historyBudget = maxPromptChars - system.length - turn.length - overhead;
    }
    if (historyBudget < 0 && web.isNotEmpty) {
      final keep = (web.length + historyBudget).clamp(0, web.length);
      web = keep < 200 ? '' : web.substring(0, keep).trimRight();
      turn = userTurn(web);
      historyBudget = maxPromptChars - system.length - turn.length - overhead;
    }
    historyBudget = historyBudget.clamp(0, (maxPromptChars * 0.35).toInt());

    // Historial reciente (hasta 6 mensajes) sin errores ni mensajes de sistema.
    final List<ChatTurn> turns = [];
    if (history != null && history.isNotEmpty) {
      final filtered = history.where((msg) {
        final text = msg['text'] ?? '';
        final sender = msg['sender'] ?? '';
        return sender != 'system' &&
            msg['error'] != '1' &&
            text.isNotEmpty &&
            !text.startsWith('[ERROR') &&
            !text.startsWith('⚠️') &&
            text != '...';
      }).toList();
      final recent = filtered.length > 6
          ? filtered.sublist(filtered.length - 6)
          : filtered;

      var used = 0;
      for (var i = recent.length - 1; i >= 0; i--) {
        final msg = recent[i];
        final cleanText =
            (msg['text'] ?? '').replaceAll(_controlChars, '').trim();
        if (used + cleanText.length > historyBudget) break;
        turns.insert(
            0,
            ChatTurn(
                msg['sender'] == 'user' ? 'user' : 'assistant', cleanText));
        used += cleanText.length;
      }
      // La conversación debe empezar con un mensaje del usuario.
      while (turns.isNotEmpty && turns.first.role != 'user') {
        turns.removeAt(0);
      }
    }

    return tpl.format(system: system, history: turns, userPrompt: turn);
  }

  Stream<String> generateResponseStream(
    String prompt,
    Map<String, dynamic> variables, {
    List<Map<String, String>>? history,
    AgentRole role = AgentRole.general,
    String? webContext,
    String? todayLabel,
  }) async* {
    if (!_isModelLoaded) {
      yield "⚠️ [ERROR HARDWARE]: El motor local no está inicializado. Descarga los pesos del modelo Hugging Face primero.";
      return;
    }

    if (_isGenerating) {
      await stop();
    }

    _isGenerating = true;

    try {
      var emitted = false;
      try {
        final first = buildPrompt(
          prompt: prompt,
          variables: variables,
          history: history,
          role: role,
          webContext: webContext,
          todayLabel: todayLabel,
        );
        await for (final chunk in _generateOnce(first, role)) {
          emitted = true;
          yield chunk;
        }
      } catch (e) {
        // Si el prompt no cupo, se reintenta una vez sin historial (solo si aún no se mostró nada).
        if (emitted || !_isGenerating) rethrow;
        debugPrint("Reintentando sin historial tras error del motor: $e");
        final retry = buildPrompt(
          prompt: prompt,
          variables: variables,
          role: role,
          webContext: webContext,
          todayLabel: todayLabel,
        );
        await for (final chunk in _generateOnce(retry, role)) {
          yield chunk;
        }
      }
    } catch (e) {
      throw LlmGenerationException(e.toString());
    } finally {
      _isGenerating = false;
    }
  }

  Stream<String> _generateOnce(String promptFormatted, AgentRole role) async* {
    // El motor nativo conserva en su caché KV todo lo procesado antes; como cada
    // turno se envía con el historial completo, sin limpiar la caché los turnos se
    // acumulaban hasta desbordar el contexto ("Failed to decode prompt").
    await _controller.clearContext();

    final maxTokens = role.maxTokens.clamp(128, _currentContextSize - 320);
    final stream = _controller.generate(
      prompt: promptFormatted,
      maxTokens: maxTokens,
      temperature: role.temperature,
      topP: role.topP,
      repeatPenalty: role.repeatPenalty,
    );

    final stops = _template.stopMarkers;
    await for (final chunk in stream) {
      if (!_isGenerating) break;
      var cut = -1;
      for (final marker in stops) {
        final i = chunk.indexOf(marker);
        if (i >= 0 && (cut < 0 || i < cut)) cut = i;
      }
      if (cut >= 0) {
        final clean = chunk.substring(0, cut);
        if (clean.isNotEmpty) yield clean;
        break;
      }
      yield chunk;
    }
  }
}

/// Error del motor local al generar una respuesta.
class LlmGenerationException implements Exception {
  final String details;
  const LlmGenerationException(this.details);

  @override
  String toString() => "LlmGenerationException: $details";
}
