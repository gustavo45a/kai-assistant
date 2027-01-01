import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vantablack_hub/models/hub_persona.dart';
import 'package:vantablack_hub/services/hub_tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HubTtsService Acoustic Profiles & Sanitizer Tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });
    test('Acoustic profiles keep subtle, natural variations per emotion', () {
      final happy =
          HubTtsService.instance.getProfileForEmotion(HubEmotion.happy);
      expect(happy.pitch, 1.06);
      expect(happy.speechRate, 0.52);

      final thinking =
          HubTtsService.instance.getProfileForEmotion(HubEmotion.thinking);
      expect(thinking.pitch, 0.97);
      expect(thinking.speechRate, 0.44);
      expect(thinking.neuralSpeed, lessThan(1.0));

      final neutral =
          HubTtsService.instance.getProfileForEmotion(HubEmotion.neutral);
      expect(neutral.pitch, 1.00);
      expect(neutral.neuralSpeed, 1.00);

      for (final profile in HubTtsService.emotionAcoustics.values) {
        expect(profile.pitch, inInclusiveRange(0.95, 1.08));
        expect(profile.neuralSpeed, inInclusiveRange(0.9, 1.1));
      }
    });

    test(
        'sanitizeForTts replaces Markdown code blocks with natural speech phrase',
        () {
      const input = """
[emo:focused] Aquí tienes la función:
```dart
void main() {
  print("Hola Mundo");
}
```
¿Deseas ejecutarla ahora?
""";

      final sanitized = HubTtsService.sanitizeForTts(input);
      expect(sanitized, contains("Aquí tienes la función:"));
      expect(sanitized,
          contains("He generado un fragmento de código en pantalla."));
      expect(sanitized, contains("¿Deseas ejecutarla ahora?"));
      expect(sanitized, isNot(contains("void main()")));
      expect(sanitized, isNot(contains("[emo:focused]")));
      expect(sanitized, isNot(contains("```")));
    });

    test('sanitizeForTts cleans inline code and preserves words', () {
      const input =
          "[emo:smug] Invoca `calculateMetrics(dataset)` para obtener el resultado en **O(1)**.";
      final sanitized = HubTtsService.sanitizeForTts(input);

      expect(sanitized, contains("calculateMetrics(dataset)"));
      expect(sanitized, contains("O(1)"));
      expect(sanitized, isNot(contains("`")));
      expect(sanitized, isNot(contains("**")));
      expect(sanitized, isNot(contains("[emo:smug]")));
    });

    test('sanitizeForTts removes ChatML, HTML and special noise symbols', () {
      const input = """
<|im_start|>assistant
[emo:happy] ¡Excelente! ### Título de sección:
- Opción *A*
- Opción *B* <span class="badge">Nuevo</span>
<|im_end|>
""";

      final sanitized = HubTtsService.sanitizeForTts(input);
      expect(
          sanitized,
          contains(
              "¡Excelente! Título de sección: - Opción A - Opción B Nuevo"));
      expect(sanitized, isNot(contains("<|im_start|>")));
      expect(sanitized, isNot(contains("<|im_end|>")));
      expect(sanitized, isNot(contains("<span")));
      expect(sanitized, isNot(contains("###")));
      expect(sanitized, isNot(contains("[emo:happy]")));
    });

    test('toggleEnabled changes TTS state correctly', () {
      HubTtsService.instance.setEnabled(true);
      expect(HubTtsService.instance.isEnabled, isTrue);

      HubTtsService.instance.toggleEnabled();
      expect(HubTtsService.instance.isEnabled, isFalse);

      HubTtsService.instance.setEnabled(true);
      expect(HubTtsService.instance.isEnabled, isTrue);
    });

    test(
        'initializeUniqueVoice persists a subtle per-device pitch in 0.96-1.04 range',
        () async {
      await HubTtsService.instance.initializeUniqueVoice();
      expect(
          HubTtsService.instance.uniqueVoicePitch, greaterThanOrEqualTo(0.96));
      expect(HubTtsService.instance.uniqueVoicePitch, lessThanOrEqualTo(1.04));
    });

    test('localeForDialect maps onboarding dialects to voice locales', () {
      expect(HubTtsService.localeForDialect('Español México'), 'es-MX');
      expect(HubTtsService.localeForDialect('Español España'), 'es-ES');
      expect(HubTtsService.localeForDialect('Español Argentina'), 'es-AR');
      expect(HubTtsService.localeForDialect('Español Neutro Internacional'),
          'es-US');
    });

    test('scoreVoice prefers exact locale, high quality and offline voices',
        () {
      final offlineMx = {
        'name': 'es-mx-x-esc-local',
        'locale': 'es-MX',
        'quality': '400',
        'network_required': '0'
      };
      final networkMx = {
        'name': 'es-mx-x-esc-network',
        'locale': 'es-MX',
        'quality': '400',
        'network_required': '1'
      };
      final offlineEs = {
        'name': 'es-es-x-eee-local',
        'locale': 'es-ES',
        'quality': '400',
        'network_required': '0'
      };
      expect(HubTtsService.scoreVoice(offlineMx, 'es-MX'),
          greaterThan(HubTtsService.scoreVoice(networkMx, 'es-MX')));
      expect(HubTtsService.scoreVoice(offlineMx, 'es-MX'),
          greaterThan(HubTtsService.scoreVoice(offlineEs, 'es-MX')));
    });
  });
}
