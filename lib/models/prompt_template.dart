/// Instrucción añadida al final del mensaje cuando el modelo es DeepSeek-R1: sin ella razona
/// en inglés y puede gastar todos sus tokens verificando sin llegar a responder.
///
/// Medido con el modelo real (18 ejecuciones, 3 problemas): solo con esta instrucción terminó
/// 6/6 y acertó 6/6 (~550 tokens). Forzar el inicio del razonamiento en español, en cambio,
/// hacía que se saltara el pensamiento y acertaba menos (5/6 y 4/6).
const String deepseekUserHint =
    '\n\n(Piensa y responde en español, con razonamiento breve.)';

/// Un turno de la conversación.
class ChatTurn {
  final String role; // 'user' | 'assistant'
  final String text;

  const ChatTurn(this.role, this.text);
}

/// Formato de prompt de cada familia de modelos. Usar el formato equivocado
/// degrada mucho la calidad, y cada especialista del orquestador es de una
/// familia distinta.
///
/// El tokenizador del motor nativo añade solo el token de inicio (BOS), por lo
/// que aquí no se escribe.
enum PromptTemplate { chatml, llama3, deepseek }

extension PromptTemplateFormat on PromptTemplate {
  /// Textos que indican fin de turno y no deben mostrarse al usuario.
  List<String> get stopMarkers {
    switch (this) {
      case PromptTemplate.chatml:
        return const ['<|im_end|>', '<|endoftext|>', '<|im_start|>'];
      case PromptTemplate.llama3:
        return const ['<|eot_id|>', '<|end_of_text|>', '<|start_header_id|>'];
      case PromptTemplate.deepseek:
        return const ['<｜end▁of▁sentence｜>', '<｜User｜>', '<｜Assistant｜>'];
    }
  }

  String format(
      {required String system,
      required List<ChatTurn> history,
      required String userPrompt}) {
    final b = StringBuffer();
    switch (this) {
      case PromptTemplate.chatml:
        b.writeln('<|im_start|>system');
        b.writeln(system);
        b.writeln('<|im_end|>');
        for (final t in history) {
          b.writeln('<|im_start|>${t.role}');
          b.writeln(t.text);
          b.writeln('<|im_end|>');
        }
        b.writeln('<|im_start|>user');
        b.writeln(userPrompt);
        b.writeln('<|im_end|>');
        b.writeln('<|im_start|>assistant');
        break;
      case PromptTemplate.llama3:
        b.write(
            '<|start_header_id|>system<|end_header_id|>\n\n$system<|eot_id|>');
        for (final t in history) {
          b.write(
              '<|start_header_id|>${t.role}<|end_header_id|>\n\n${t.text}<|eot_id|>');
        }
        b.write(
            '<|start_header_id|>user<|end_header_id|>\n\n$userPrompt<|eot_id|>');
        b.write('<|start_header_id|>assistant<|end_header_id|>\n\n');
        break;
      case PromptTemplate.deepseek:
        // DeepSeek-R1 recomienda las instrucciones al inicio y abrir la etiqueta de
        // razonamiento al final para que siempre piense antes de responder.
        b.write(system);
        for (final t in history) {
          if (t.role == 'user') {
            b.write('<｜User｜>${t.text}');
          } else {
            b.write('<｜Assistant｜>${t.text}<｜end▁of▁sentence｜>');
          }
        }
        b.write('<｜User｜>$userPrompt$deepseekUserHint<｜Assistant｜><think>\n');
        break;
    }
    return b.toString();
  }
}
