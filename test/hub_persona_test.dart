import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/chat_thread.dart';
import 'package:vantablack_hub/models/hub_persona.dart';

void main() {
  group('HubPersona & HubEmotion Tests', () {
    test('HubEmotion enum tags and properties', () {
      expect(HubEmotion.neutral.tag, '[emo:neutral]');
      expect(HubEmotion.happy.tag, '[emo:happy]');
      expect(HubEmotion.thinking.tag, '[emo:thinking]');
      expect(HubEmotion.focused.tag, '[emo:focused]');
      expect(HubEmotion.smug.tag, '[emo:smug]');

      expect(HubEmotion.neutral.spriteFileName, 'hub_neutral');
      expect(HubEmotion.fromTag('[emo:thinking]'), HubEmotion.thinking);
      expect(HubEmotion.fromTag('focused'), HubEmotion.focused);
      expect(HubEmotion.fromTag('invalid'), HubEmotion.neutral);
    });

    test('HubPersona builds rich system prompt for Normal Mode', () {
      final prompt = HubPersona.buildSystemPrompt(
        mode: CoreMode.normal,
        username: "Gustavo",
        learnedMemories: ["Usa Flutter y Dart", "Prefiere Clean Architecture"],
      );

      expect(prompt, contains("Eres Vantablack Hub"));
      expect(prompt, contains("Gustavo"));
      expect(prompt, isNot(contains("[emo:")),
          reason: "la emoción se deduce en la app, no se pide al modelo");
      expect(prompt, contains("MODO NORMAL"));
      expect(prompt, contains("Usa Flutter y Dart"));
    });

    test('HubPersona builds rich system prompt for Student Mode', () {
      final prompt = HubPersona.buildSystemPrompt(
        mode: CoreMode.estudiante,
        username: "Alex",
      );

      expect(prompt, contains("MODO ESTUDIANTE"));
      expect(prompt, contains("Chain of Thought"));
      expect(prompt, contains("Alex"));
    });

    test(
        'una etiqueta suelta como "[thinking]" (sin "emo:") se quita y no se muestra',
        () {
      final only = HubPersona.extractEmotionFromStream('[thinking]');
      expect(only.detectedEmotion, HubEmotion.thinking);
      expect(only.cleanText, '');
      final withText =
          HubPersona.extractEmotionFromStream('[neutral] Uso Flutter y Dart.');
      expect(withText.detectedEmotion, HubEmotion.neutral);
      expect(withText.cleanText, 'Uso Flutter y Dart.');
      expect(HubPersona.cleanEmotionTags('[Thinking]\nHola'), 'Hola');
    });

    test('HubEmotion.infer deduce la emoción por especialidad y contenido', () {
      expect(HubEmotion.infer(text: 'x', role: 'code'), HubEmotion.focused);
      expect(
          HubEmotion.infer(text: 'x', role: 'reasoning'), HubEmotion.thinking);
      expect(HubEmotion.infer(text: '¡Listo, quedó!'), HubEmotion.happy);
      expect(HubEmotion.infer(text: 'Aquí va:\n```dart\nvoid main(){}\n```'),
          HubEmotion.focused);
      expect(HubEmotion.infer(text: 'La capital es Ulán Bator.'),
          HubEmotion.neutral);
    });

    test('extractEmotionFromStream parses leading emotion tag and clean text',
        () {
      const streamText = "[emo:smug] Aquí está la solución óptima en O(log n).";
      final result = HubPersona.extractEmotionFromStream(streamText);

      expect(result.detectedEmotion, HubEmotion.smug);
      expect(result.cleanText, "Aquí está la solución óptima en O(log n).");
    });

    test(
        'extractEmotionFromStream handles in-progress partial tag without leaking bracket',
        () {
      const partial1 = "[";
      final res1 = HubPersona.extractEmotionFromStream(partial1);
      expect(res1.detectedEmotion, isNull);
      expect(res1.cleanText, "");

      const partial2 = "[emo:thi";
      final res2 = HubPersona.extractEmotionFromStream(partial2);
      expect(res2.detectedEmotion, isNull);
      expect(res2.cleanText, "");

      const fullTag = "[emo:thinking] Analizando...";
      final res3 = HubPersona.extractEmotionFromStream(fullTag);
      expect(res3.detectedEmotion, HubEmotion.thinking);
      expect(res3.cleanText, "Analizando...");
    });

    test('cleanEmotionTags removes all emotion tags cleanly', () {
      const text = "[emo:happy] ¡Hola mundo! [emo:neutral]";
      final clean = HubPersona.cleanEmotionTags(text);
      expect(clean, "¡Hola mundo!");
    });
  });
}
