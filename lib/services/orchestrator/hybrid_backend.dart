import 'package:flutter/foundation.dart';
import '../../models/agent_role.dart';
import '../../models/local_model.dart';
import '../../models/prompt_template.dart';
import '../device_profile.dart';
import '../local_llm_service.dart';
import '../z_engine_service.dart';
import '../desktop/llama_server_manager.dart';
import 'desktop_backend.dart';
import 'orchestrator_service.dart';
import 'orchestrator_settings.dart';

/// Usa el motor Z para los modelos que soporta y llama.cpp para el resto: el motor portable (tipo 2)
/// habla ChatML (Qwen), Llama 3 y DeepSeek; el anterior (tipo 1) solo ChatML.
/// Si Z no está en esta compilación, no puede cargar el modelo o falla, se usa llama.cpp.
class HybridBackend implements OrchestratorBackend {
  final OrchestratorBackend _llama;
  final ZEngineService _z;
  final Future<void> Function() _unloadLlama;
  final String Function({
    required String prompt,
    required Map<String, dynamic> variables,
    List<Map<String, String>>? history,
    int? overrideContextSize,
    PromptTemplate? template,
    AgentRole role,
    String? webContext,
    String? todayLabel,
  }) _buildPrompt;
  final EngineMode Function() _mode;
  final int Function() _contextSize;

  /// Motor activo con el modelo cargado.
  bool _zActive = false;
  String? _zModelId;
  PromptTemplate _zTemplate = PromptTemplate.chatml;

  HybridBackend({
    required OrchestratorBackend llama,
    required ZEngineService z,
    required Future<void> Function() unloadLlama,
    required String Function({
      required String prompt,
      required Map<String, dynamic> variables,
      List<Map<String, String>>? history,
      int? overrideContextSize,
      PromptTemplate? template,
      AgentRole role,
      String? webContext,
      String? todayLabel,
    }) buildPrompt,
    required EngineMode Function() mode,
    required int Function() contextSize,
  })  : _llama = llama,
        _z = z,
        _unloadLlama = unloadLlama,
        _buildPrompt = buildPrompt,
        _mode = mode,
        _contextSize = contextSize;

  /// Configuración real de la app.
  factory HybridBackend.standard() {
    final llm = LocalLLMService.instance;
    // PC (Windows / Linux): llama-server con GPU Vulkan. Android: llama.cpp y el motor Z nativos.
    if (LlamaServerManager.supported) {
      final desktop = DesktopLlamaBackend(
        server: LlamaServerManager.instance,
        buildPrompt: llm.buildPrompt,
        contextSize: () => DeviceProfile.instance.llmContextSize,
        useGpu: () => OrchestratorSettings.instance.gpu,
      );
      return HybridBackend(
        llama: desktop,
        z: ZEngineService.instance,
        unloadLlama: desktop.unload,
        buildPrompt: llm.buildPrompt,
        mode: () => EngineMode.llama,
        contextSize: () => DeviceProfile.instance.llmContextSize,
      );
    }
    return HybridBackend(
      llama: LocalLlmBackend(llm),
      z: ZEngineService.instance,
      unloadLlama: llm.unload,
      buildPrompt: llm.buildPrompt,
      mode: () => OrchestratorSettings.instance.engine,
      contextSize: () => DeviceProfile.instance.llmContextSize,
    );
  }

  /// Motor que se está usando ('Z' o 'llama.cpp'); útil para mostrarlo en la interfaz.
  String get engineName => _zActive ? 'Z' : 'llama.cpp';

  @override
  String? get loadedModelId => _zActive ? _zModelId : _llama.loadedModelId;

  /// [kind] es el tipo de motor Z de la compilación (ver [ZEngineService.kind]).
  static bool supportsZ(LocalModel model, int kind) =>
      kind >= 2 || (kind == 1 && model.template == PromptTemplate.chatml);

  @override
  Future<void> loadModel(LocalModel model, String path,
      {int threads = 4}) async {
    if (_mode() == EngineMode.auto && supportsZ(model, await _z.kind())) {
      if (_zActive && _zModelId == model.id && _z.loadedPath == path) return;
      // Un solo motor con modelo en memoria a la vez: se libera el de llama.cpp.
      if (_llama.loadedModelId != null) await _unloadLlama();
      if (await _z.load(path, threads: threads, contextSize: _contextSize())) {
        _zActive = true;
        _zModelId = model.id;
        _zTemplate = model.template;
        return;
      }
      debugPrint('Motor Z no pudo cargar ${model.id}; se usa llama.cpp.');
    }
    if (_zActive) {
      await _z.free();
      _zActive = false;
      _zModelId = null;
    }
    await _llama.loadModel(model, path, threads: threads);
  }

  @override
  Stream<String> generate(
    String prompt,
    Map<String, dynamic> variables, {
    List<Map<String, String>>? history,
    AgentRole role = AgentRole.general,
    String? webContext,
    String? todayLabel,
  }) {
    if (!_zActive) {
      return _llama.generate(prompt, variables,
          history: history,
          role: role,
          webContext: webContext,
          todayLabel: todayLabel);
    }
    final ctx = _contextSize();
    final full = _buildPrompt(
      prompt: prompt,
      variables: variables,
      history: history,
      overrideContextSize: ctx,
      template: _zTemplate,
      role: role,
      webContext: webContext,
      todayLabel: todayLabel,
    );
    return _z.generate(
      full,
      ZSampling(
        temperature: role.temperature,
        topP: role.topP,
        repeatPenalty: role.repeatPenalty,
        maxTokens: role.maxTokens.clamp(128, ctx - 320),
      ),
    );
  }

  @override
  Future<void> stop() async {
    if (_zActive) await _z.stop();
    await _llama.stop();
  }
}
