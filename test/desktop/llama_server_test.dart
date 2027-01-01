import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/models/local_model.dart';
import 'package:vantablack_hub/models/prompt_template.dart';
import 'package:vantablack_hub/services/desktop/llama_server_manager.dart';
import 'package:vantablack_hub/services/orchestrator/desktop_backend.dart';
import 'package:vantablack_hub/services/orchestrator/model_catalog.dart';

/// Prueba de extremo a extremo contra un `llama-server` real. Se activa con:
///   LLAMA_SERVER_BIN=/ruta/llama-server LLAMA_TEST_MODEL=/ruta/modelo.gguf flutter test test/desktop
void main() {
  test('elige la build de Vulkan correcta de la release de llama.cpp', () {
    expect(
        LlamaServerManager.isWantedAsset('llama-b9999-bin-win-vulkan-x64.zip',
            windows: true),
        isTrue);
    expect(
        LlamaServerManager.isWantedAsset('llama-b9999-bin-win-cpu-x64.zip',
            windows: true),
        isFalse);
    expect(
        LlamaServerManager.isWantedAsset(
            'cudart-llama-bin-win-cuda-12.4-x64.zip',
            windows: true),
        isFalse);
    expect(
        LlamaServerManager.isWantedAsset(
            'llama-b9999-bin-ubuntu-vulkan-x64.tar.gz',
            windows: false),
        isTrue);
    expect(
        LlamaServerManager.isWantedAsset('llama-b9999-bin-win-vulkan-x64.zip',
            windows: false),
        isFalse);
  });

  test('argumentos: GPU automática o CPU, un solo hueco y solo en localhost',
      () {
    final gpu = LlamaServerManager.buildArgs(
        model: 'm.gguf', port: 8123, ctx: 2048, threads: 6, gpu: true);
    expect(gpu, containsAllInOrder(['-m', 'm.gguf']));
    expect(gpu[gpu.indexOf('-ngl') + 1], 'auto');
    expect(gpu[gpu.indexOf('--host') + 1], '127.0.0.1');
    expect(gpu[gpu.indexOf('-np') + 1], '1');
    expect(gpu, contains('--no-webui'));
    final cpu = LlamaServerManager.buildArgs(
        model: 'm.gguf', port: 8123, ctx: 2048, threads: 6, gpu: false);
    expect(cpu[cpu.indexOf('-ngl') + 1], '0');
  });

  test('lee de la salida de llama-server qué GPU usa y cuántas capas', () {
    final m = LlamaServerManager();
    expect(
        m.parseLine(
            'ggml_vulkan: 0 = NVIDIA GeForce RTX 4060 (NVIDIA) | uma: 0 | fp16: 1',
            gpu: true),
        'GPU: NVIDIA GeForce RTX 4060 (Vulkan)');
    expect(
        m.parseLine('load_tensors: offloaded 17/17 layers to GPU', gpu: true),
        'GPU: 17/17 capas en la VRAM');
    expect(m.parseLine('load_tensors: offloaded 0/17 layers to GPU', gpu: true),
        startsWith('CPU'));
    expect(m.parseLine('cualquier otra línea', gpu: true), isNull);
  });

  final bin = Platform.environment['LLAMA_SERVER_BIN'];
  final model = Platform.environment['LLAMA_TEST_MODEL'];
  test(
      'extremo a extremo: arranca llama-server, genera en streaming y se detiene',
      () async {
    final server = LlamaServerManager();
    final backend = DesktopLlamaBackend(
      server: server,
      buildPrompt: (
              {required prompt,
              required variables,
              history,
              overrideContextSize,
              template,
              role = AgentRole.general,
              webContext,
              todayLabel}) =>
          '<|im_start|>user\n$prompt<|im_end|>\n<|im_start|>assistant\n',
      contextSize: () => 1024,
      useGpu: () =>
          false, // aquí no hay GPU; el camino con GPU solo cambia el argumento -ngl
    );
    // El arranque usa el binario indicado; _launch se invoca a través de start().
    await server.start(
        modelPath: model!,
        contextSize: 1024,
        threads: 4,
        useGpu: false,
        binary: bin);
    expect(server.running, isTrue);
    final m = ModelCatalog.build()
        .firstWhere((m) => m.template == PromptTemplate.chatml);
    await backend.loadModel(m, model,
        threads: 4); // mismo modelo y contexto: no reinicia
    expect(backend.loadedModelId, m.id);

    final text = StringBuffer();
    var chunks = 0;
    await for (final c in backend.generate(
        'Responde solo con la palabra: hola', const {},
        role: AgentRole.quick)) {
      text.write(c);
      chunks++;
    }
    // ignore: avoid_print
    print('respuesta ($chunks fragmentos): ${text.toString().trim()}');
    expect(text.toString().trim(), isNotEmpty);
    expect(chunks, greaterThan(1), reason: 'debe llegar en streaming');

    // Cancelar a mitad: la generación se corta y el servidor sigue vivo.
    var n = 0;
    await for (final _ in backend.generate(
        'Cuenta del 1 al 200 separando con comas', const {},
        role: AgentRole.general)) {
      if (++n == 3) {
        await backend.stop();
        break;
      }
    }
    expect(server.running, isTrue);

    await backend.unload();
    expect(server.running, isFalse);
    expect(backend.loadedModelId, isNull);
  },
      skip: (bin == null || model == null)
          ? 'defina LLAMA_SERVER_BIN y LLAMA_TEST_MODEL para la prueba con llama-server real'
          : false,
      timeout: const Timeout(Duration(minutes: 5)));

  test('busca la build entre varias releases (la "última" puede no traerla)',
      () {
    final releases = [
      {
        'tag_name': 'v1.3.0',
        'assets': [
          {'name': 'otra-cosa.zip'}
        ]
      },
      {
        'tag_name': 'b9999',
        'draft': true,
        'assets': [
          {'name': 'llama-b9999-bin-win-vulkan-x64.zip'}
        ]
      },
      {
        'tag_name': 'b9998',
        'assets': [
          {'name': 'llama-b9998-bin-win-cpu-x64.zip'},
          {
            'name': 'llama-b9998-bin-win-vulkan-x64.zip',
            'browser_download_url': 'u'
          }
        ]
      },
      {
        'tag_name': 'b9997',
        'assets': [
          {'name': 'llama-b9997-bin-win-vulkan-x64.zip'}
        ]
      },
    ];
    expect(LlamaServerManager.pickAsset(releases, windows: true)!['name'],
        'llama-b9998-bin-win-vulkan-x64.zip');
    expect(LlamaServerManager.pickAsset(releases, windows: false), isNull);
    expect(LlamaServerManager.pickAsset(const [], windows: true), isNull);
  });

  test('LocalModel usado en la prueba existe en el catálogo', () {
    expect(
        ModelCatalog.build()
            .any((LocalModel m) => m.template == PromptTemplate.chatml),
        isTrue);
  });
}
