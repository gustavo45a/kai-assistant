import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../../models/agent_role.dart';
import '../../models/local_model.dart';
import '../../models/prompt_template.dart';
import '../desktop/llama_server_manager.dart';
import 'orchestrator_service.dart';

/// Motor de PC: habla con `llama-server` (con GPU Vulkan) por HTTP local. Usa las mismas plantillas de
/// prompt y los mismos parámetros por rol que el motor de Android.
class DesktopLlamaBackend implements OrchestratorBackend {
  final LlamaServerManager _server;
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
  final int Function() _contextSize;
  final bool Function() _useGpu;

  String? _loadedId;
  PromptTemplate _template = PromptTemplate.chatml;
  HttpClient? _http;

  DesktopLlamaBackend({
    required LlamaServerManager server,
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
    required int Function() contextSize,
    required bool Function() useGpu,
  })  : _server = server,
        _buildPrompt = buildPrompt,
        _contextSize = contextSize,
        _useGpu = useGpu;

  @override
  String? get loadedModelId => _server.running ? _loadedId : null;

  @override
  Future<void> loadModel(LocalModel model, String path,
      {int threads = 4}) async {
    // El servidor se reinicia si cambia el modelo, el contexto o el uso de GPU.
    await _server.start(
        modelPath: path,
        contextSize: _contextSize(),
        threads: threads,
        useGpu: _useGpu());
    _loadedId = model.id;
    _template = model.template;
  }

  Future<Map<String, dynamic>> _postJson(
      HttpClient client, String path, Map<String, dynamic> body) async {
    final req = await client.postUrl(_server.baseUri.resolve(path));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200)
      throw Exception('llama-server respondió ${res.statusCode}: $text');
    return jsonDecode(text) as Map<String, dynamic>;
  }

  @override
  Stream<String> generate(
    String prompt,
    Map<String, dynamic> variables, {
    List<Map<String, String>>? history,
    AgentRole role = AgentRole.general,
    String? webContext,
    String? todayLabel,
  }) async* {
    if (!_server.running) {
      yield '⚠️ [ERROR]: El motor de PC no está iniciado. Carga un modelo primero.';
      return;
    }
    await stop();
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    _http = client;
    try {
      final ctx = _contextSize();
      final full = _buildPrompt(
        prompt: prompt,
        variables: variables,
        history: history,
        overrideContextSize: ctx,
        template: _template,
        role: role,
        webContext: webContext,
        todayLabel: todayLabel,
      );
      // Se envía el prompt ya convertido en tokens, sin el BOS automático del servidor: las plantillas de
      // Llama 3 ya traen `<|begin_of_text|>` y un segundo BOS empeora las respuestas.
      final tok = await _postJson(client, '/tokenize',
          {'content': full, 'add_special': false, 'parse_special': true});
      final tokens = (tok['tokens'] as List).cast<int>();
      final stops = _template.stopMarkers;
      final req = await client.postUrl(_server.baseUri.resolve('/completion'));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({
        'prompt': tokens,
        'n_predict': role.maxTokens.clamp(128, ctx - 320),
        'temperature': role.temperature,
        'top_k': 40,
        'top_p': role.topP,
        'min_p': 0.05,
        'repeat_penalty': role.repeatPenalty,
        'stream': true,
        'cache_prompt': true,
        'stop': stops,
      })));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw Exception(
            'llama-server respondió ${res.statusCode}: ${await res.transform(utf8.decoder).join()}');
      }
      var buffer = '';
      await for (final piece in res.transform(utf8.decoder)) {
        buffer += piece;
        var nl = buffer.indexOf('\n');
        while (nl >= 0) {
          final line = buffer.substring(0, nl).trim();
          buffer = buffer.substring(nl + 1);
          nl = buffer.indexOf('\n');
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data.isEmpty || data == '[DONE]') continue;
          final j = jsonDecode(data) as Map<String, dynamic>;
          final content = (j['content'] as String?) ?? '';
          if (content.isNotEmpty) yield content;
          if (j['stop'] == true) return;
        }
      }
    } finally {
      if (identical(_http, client)) _http = null;
      client.close(force: true);
    }
  }

  @override
  Future<void> stop() async {
    // Cerrar la conexión hace que llama-server deje de generar.
    _http?.close(force: true);
    _http = null;
  }

  /// Libera la VRAM/RAM del modelo.
  Future<void> unload() async {
    await stop();
    await _server.stop();
    _loadedId = null;
  }
}
