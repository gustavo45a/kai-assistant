import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/models/prompt_template.dart';
import 'package:vantablack_hub/services/local_llm_service.dart';

const _vars = {'username': 'Alex', 'modoEstudiante': false};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PromptTemplate.format', () {
    const history = [
      ChatTurn('user', 'Hola'),
      ChatTurn('assistant', 'Hola, ¿qué tal?')
    ];

    test('ChatML', () {
      final p = PromptTemplate.chatml
          .format(system: 'SYS', history: history, userPrompt: 'Pregunta');
      expect(p, startsWith('<|im_start|>system\nSYS\n<|im_end|>'));
      expect(p, contains('<|im_start|>assistant\nHola, ¿qué tal?\n<|im_end|>'));
      expect(
          p,
          endsWith(
              '<|im_start|>user\nPregunta\n<|im_end|>\n<|im_start|>assistant\n'));
    });

    test('Llama 3: usa cabeceras y <|eot_id|>, sin repetir el token de inicio',
        () {
      final p = PromptTemplate.llama3
          .format(system: 'SYS', history: history, userPrompt: 'Pregunta');
      expect(
          p,
          startsWith(
              '<|start_header_id|>system<|end_header_id|>\n\nSYS<|eot_id|>'));
      expect(
          p,
          contains(
              '<|start_header_id|>user<|end_header_id|>\n\nHola<|eot_id|>'));
      expect(
          p,
          endsWith(
              '<|start_header_id|>user<|end_header_id|>\n\nPregunta<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n'));
      expect(p, isNot(contains('<|begin_of_text|>')));
    });

    test(
        'DeepSeek R1: sistema al inicio, User/Assistant de ancho completo y <think> abierto',
        () {
      final p = PromptTemplate.deepseek
          .format(system: 'SYS', history: history, userPrompt: 'Pregunta');
      expect(
          p,
          startsWith(
              'SYS<｜User｜>Hola<｜Assistant｜>Hola, ¿qué tal?<｜end▁of▁sentence｜>'));
      expect(p,
          endsWith('<｜User｜>Pregunta$deepseekUserHint<｜Assistant｜><think>\n'));
      expect(p, contains('español'),
          reason: 'el modelo debe razonar en español');
    });
  });

  group('LocalLLMService.buildPrompt', () {
    final llm = LocalLLMService.instance;

    test('agrega las fuentes y la fecha junto a la pregunta', () {
      final p = llm.buildPrompt(
        prompt: '¿Cuál es la capital de Mongolia?',
        variables: _vars,
        template: PromptTemplate.chatml,
        overrideContextSize: 2048,
        webContext: '[1] Ulán Bator (es.wikipedia.org)\nEs la capital.',
        todayLabel: '8 de diciembre de 2026',
      );
      expect(p, contains('Fecha de hoy: 8 de diciembre de 2026.'));
      expect(p, contains('FUENTES:\n[1] Ulán Bator'));
      expect(p, contains('PREGUNTA: ¿Cuál es la capital de Mongolia?'));
    });

    test('sin fuentes no agrega ninguna instrucción de fuentes', () {
      final p = llm.buildPrompt(
          prompt: 'Hola',
          variables: _vars,
          template: PromptTemplate.chatml,
          overrideContextSize: 2048);
      expect(p, isNot(contains('FUENTES')));
    });

    test('la especialidad añade sus instrucciones al sistema', () {
      final code = llm.buildPrompt(
          prompt: 'x',
          variables: _vars,
          template: PromptTemplate.chatml,
          role: AgentRole.code,
          overrideContextSize: 2048);
      expect(code, contains('ESPECIALIDAD ACTIVA: PROGRAMACIÓN'));
      final general = llm.buildPrompt(
          prompt: 'x',
          variables: _vars,
          template: PromptTemplate.chatml,
          overrideContextSize: 2048);
      expect(general, isNot(contains('ESPECIALIDAD ACTIVA')));
    });

    test(
        'con contexto de 1024 tokens el prompt de sistema es compacto y ya no pide etiquetas de emoción',
        () {
      final small = llm.buildPrompt(
          prompt: 'x',
          variables: _vars,
          template: PromptTemplate.chatml,
          overrideContextSize: 1024);
      final big = llm.buildPrompt(
          prompt: 'x',
          variables: _vars,
          template: PromptTemplate.chatml,
          overrideContextSize: 2048);
      expect(small.length, lessThan(big.length ~/ 2));
      expect(small, isNot(contains('[emo:')));
      expect(small, contains('Alex'));
    });

    test(
        'el prompt nunca excede el presupuesto, ni con fuentes e historial largos',
        () {
      final history = List.generate(
          10,
          (i) => {
                'sender': i.isEven ? 'user' : 'assistant',
                'text': 'Mensaje largo número $i ${'palabra ' * 80}'
              });
      for (final ctx in [1024, 2048]) {
        for (final role in AgentRole.values) {
          final p = llm.buildPrompt(
            prompt: 'Pregunta ${'detalle ' * 40}',
            variables: {
              ..._vars,
              'memoriaAprendida': List.generate(
                  20, (i) => 'Recuerdo número $i del usuario con detalle')
            },
            history: history,
            template: PromptTemplate.llama3,
            role: role,
            overrideContextSize: ctx,
            webContext: '[1] Fuente (a.com)\n${'texto de la fuente ' * 60}',
            todayLabel: '8 de diciembre de 2026',
          );
          final reserved = role.maxTokens.clamp(128, ctx - 320);
          // ~3.2 caracteres por token; debe caber con el espacio reservado para responder.
          final promptTokens = p.length / 3.2;
          expect(promptTokens + reserved, lessThanOrEqualTo(ctx * 1.12),
              reason: 'ctx=$ctx role=$role len=${p.length}');
        }
      }
    });

    test(
        'la conversación del historial siempre empieza con un mensaje del usuario',
        () {
      final p = llm.buildPrompt(
        prompt: 'Nueva',
        variables: _vars,
        template: PromptTemplate.chatml,
        overrideContextSize: 2048,
        history: const [
          {'sender': 'assistant', 'text': 'Respuesta suelta'},
          {'sender': 'user', 'text': 'Pregunta previa'},
          {'sender': 'assistant', 'text': 'Respuesta previa'},
        ],
      );
      expect(p, isNot(contains('Respuesta suelta')));
      expect(p, contains('Pregunta previa'));
    });
  });
}
