import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/models/local_model.dart';
import 'package:vantablack_hub/models/prompt_template.dart';
import 'package:vantablack_hub/services/orchestrator/hybrid_backend.dart';
import 'package:vantablack_hub/services/orchestrator/model_catalog.dart';
import 'package:vantablack_hub/services/orchestrator/orchestrator_service.dart';
import 'package:vantablack_hub/services/orchestrator/orchestrator_settings.dart';
import 'package:vantablack_hub/services/z_engine_service.dart';

class _FakeLlama implements OrchestratorBackend {
  String? loaded;
  int generated = 0;
  @override
  String? get loadedModelId => loaded;
  @override
  Future<void> loadModel(LocalModel model, String path,
          {int threads = 4}) async =>
      loaded = model.id;
  @override
  Stream<String> generate(String prompt, Map<String, dynamic> variables,
      {List<Map<String, String>>? history,
      AgentRole role = AgentRole.general,
      String? webContext,
      String? todayLabel}) {
    generated++;
    return Stream.value('llama');
  }

  @override
  Future<void> stop() async {}
}

LocalModel _model(PromptTemplate t) =>
    ModelCatalog.build().firstWhere((m) => m.template == t);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kai/zengine');
  late List<String> calls;
  late bool zAvailable;
  late bool zLoadOk;

  setUp(() {
    calls = [];
    zAvailable = true;
    zLoadOk = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'available':
          return zAvailable;
        case 'load':
          return zLoadOk;
      }
      return null;
    });
  });

  HybridBackend make(_FakeLlama llama,
          {EngineMode mode = EngineMode.auto, List<String>? unloads}) =>
      HybridBackend(
        llama: llama,
        z: ZEngineService(),
        unloadLlama: () async {
          unloads?.add('unload');
          llama.loaded = null;
        },
        buildPrompt: (
                {required prompt,
                required variables,
                history,
                overrideContextSize,
                template,
                role = AgentRole.general,
                webContext,
                todayLabel}) =>
            'PROMPT:$prompt',
        mode: () => mode,
        contextSize: () => 2048,
      );

  test('un modelo ChatML (Qwen) usa el motor Z', () async {
    final llama = _FakeLlama();
    final b = make(llama);
    final m = _model(PromptTemplate.chatml);
    await b.loadModel(m, '/m/qwen.gguf');
    expect(b.engineName, 'Z');
    expect(b.loadedModelId, m.id);
    expect(llama.loaded, isNull);
  });

  test('Llama 3 y DeepSeek no se envían a Z (otra plantilla)', () async {
    for (final t in [PromptTemplate.llama3, PromptTemplate.deepseek]) {
      final llama = _FakeLlama();
      final b = make(llama);
      await b.loadModel(_model(t), '/m/x.gguf');
      expect(b.engineName, 'llama.cpp', reason: '$t');
      expect(llama.loaded, isNotNull);
      expect(calls.contains('load'), isFalse);
    }
  });

  test('sin motor Z en la compilación se usa llama.cpp', () async {
    zAvailable = false;
    final llama = _FakeLlama();
    final b = make(llama);
    await b.loadModel(_model(PromptTemplate.chatml), '/m/qwen.gguf');
    expect(b.engineName, 'llama.cpp');
    expect(llama.loaded, isNotNull);
  });

  test('si Z no puede cargar el modelo, cae a llama.cpp', () async {
    zLoadOk = false;
    final llama = _FakeLlama();
    final b = make(llama);
    await b.loadModel(_model(PromptTemplate.chatml), '/m/qwen.gguf');
    expect(b.engineName, 'llama.cpp');
    expect(llama.loaded, isNotNull);
  });

  test('el ajuste "llama.cpp" desactiva Z', () async {
    final llama = _FakeLlama();
    final b = make(llama, mode: EngineMode.llama);
    await b.loadModel(_model(PromptTemplate.chatml), '/m/qwen.gguf');
    expect(b.engineName, 'llama.cpp');
    expect(calls.contains('load'), isFalse);
  });

  test('al pasar de llama.cpp a Z se libera el modelo de llama.cpp', () async {
    final llama = _FakeLlama()..loaded = 'otro';
    final unloads = <String>[];
    final b = make(llama, unloads: unloads);
    await b.loadModel(_model(PromptTemplate.chatml), '/m/qwen.gguf');
    expect(unloads, ['unload']);
    expect(b.engineName, 'Z');
  });

  test('al pasar de Z a un modelo Llama 3 se libera Z', () async {
    final llama = _FakeLlama();
    final b = make(llama);
    await b.loadModel(_model(PromptTemplate.chatml), '/m/qwen.gguf');
    await b.loadModel(_model(PromptTemplate.llama3), '/m/llama.gguf');
    expect(calls, contains('free'));
    expect(b.engineName, 'llama.cpp');
    expect(llama.loaded, isNotNull);
  });
}
