import 'package:flutter/material.dart';
import 'chat_thread.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Emociones soportadas por el motor cognitivo de Vantablack Hub.
enum HubEmotion {
  neutral,
  happy,
  thinking,
  focused,
  smug;

  /// Tag de emoción estricto que Vantablack Hub debe emitir en el stream.
  String get tag => '[emo:$name]';

  /// Nombre base del archivo sprite en disco o assets.
  String get spriteFileName => 'hub_$name';

  /// Nombre legible para interfaces y accesibilidad.
  String get label {
    switch (this) {
      case HubEmotion.neutral:
        return 'Neutral';
      case HubEmotion.happy:
        return 'Feliz';
      case HubEmotion.thinking:
        return 'Pensando';
      case HubEmotion.focused:
        return 'Enfocado';
      case HubEmotion.smug:
        return 'Confiado';
    }
  }

  /// Icono Material de respaldo cuando el sprite no está en almacenamiento local.
  IconData get fallbackIcon {
    switch (this) {
      case HubEmotion.neutral:
        return HubIcons.pets_rounded;
      case HubEmotion.happy:
        return HubIcons.sentiment_very_satisfied_rounded;
      case HubEmotion.thinking:
        return HubIcons.psychology_rounded;
      case HubEmotion.focused:
        return HubIcons.terminal_rounded;
      case HubEmotion.smug:
        return HubIcons.auto_awesome_rounded;
    }
  }

  /// Color distintivo de aura / acento para cada emoción.
  Color get moodColor {
    switch (this) {
      case HubEmotion.neutral:
        return const Color(0xFF00B4D8);
      case HubEmotion.happy:
        return const Color(0xFF2ECC71);
      case HubEmotion.thinking:
        return const Color(0xFFFF9500);
      case HubEmotion.focused:
        return const Color(0xFF00E5FF);
      case HubEmotion.smug:
        return const Color(0xFF9D4EDD);
    }
  }

  /// Parser de strings o tags completos como `[emo:thinking]` o `thinking`.
  static HubEmotion fromTag(String? raw) {
    if (raw == null || raw.trim().isEmpty) return HubEmotion.neutral;
    final clean = raw
        .replaceAll('[', '')
        .replaceAll(']', '')
        .replaceAll('emo:', '')
        .trim()
        .toLowerCase();
    for (final emotion in HubEmotion.values) {
      if (emotion.name == clean) return emotion;
    }
    return HubEmotion.neutral;
  }

  /// Deduce la emoción de Vantablack Hub a partir de la especialidad y del texto de la respuesta.
  static HubEmotion infer({required String text, String? role}) {
    if (role == 'code') return HubEmotion.focused;
    if (role == 'reasoning') return HubEmotion.thinking;
    final t = text.toLowerCase();
    if (text.contains('```')) return HubEmotion.focused;
    if (RegExp(
            r'¡|\b(genial|excelente|perfecto|listo|encantad[oa]|con gusto|claro que sí)\b')
        .hasMatch(t)) {
      return HubEmotion.happy;
    }
    return HubEmotion.neutral;
  }

  /// Busca el primer tag `[emo:xxx]` dentro de una cadena de texto.
  static HubEmotion? parseFromText(String text) {
    final regex = RegExp(
        r'\[\s*(?:emo\s*[:=]\s*)?(neutral|happy|thinking|focused|smug)\s*\]',
        caseSensitive: false);
    final match = regex.firstMatch(text);
    if (match != null && match.groupCount >= 1) {
      final tagVal = match.group(1)!.toLowerCase();
      for (final emotion in HubEmotion.values) {
        if (emotion.name == tagVal) return emotion;
      }
    }
    return null;
  }
}

/// Resultado del parseo reactivo del stream de texto con detección de emoción.
class EmotionParseResult {
  final HubEmotion? detectedEmotion;
  final String cleanText;
  final String rawText;

  const EmotionParseResult({
    required this.detectedEmotion,
    required this.cleanText,
    required this.rawText,
  });
}

/// Entidad central de la personalidad y motor cognitivo de Vantablack Hub.
class HubPersona {
  static const String name = "Vantablack Hub";
  static const String version = "3.0.0";
  static const String roleTitle =
      "Asistente Técnico de Élite & Motor Cognitivo Local";

  /// Definición de identidad oficial de Vantablack Hub:
  /// Asistente técnico de élite, proactivo, con un tono suave, cercano y ligeramente
  /// juguetón (sutil femboy/furry), pero enfocado al 100% en la excelencia en programación,
  /// arquitectura de software y razonamiento lógico.
  static const String identityDescription =
      "Asistente técnico de élite oficial de Vantablack Hub. Combina calidez, proactividad y "
      "un sutil tono cercano/juguetón con una disciplina técnica inquebrantable en desarrollo "
      "de software, algoritmos y diseño de sistemas.";

  /// Tags de emoción soportados oficialmente.
  static const List<String> supportedEmotionTags = [
    '[emo:neutral]',
    '[emo:happy]',
    '[emo:thinking]',
    '[emo:focused]',
    '[emo:smug]',
  ];

  /// Ensambla el System Prompt completo de Vantablack Hub asegurando las directrices de código,
  /// emoción obligatoria inicial, context budget y memorias continuas.
  static String buildSystemPrompt({
    required CoreMode mode,
    String? username,
    List<String>? learnedMemories,
    int maxPromptChars = 2400,
    bool compact = false,
    String roleInstructions = '',
  }) {
    final userLabel = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : "Usuario";
    final buffer = StringBuffer();

    if (compact)
      return _buildCompactSystemPrompt(
          mode, userLabel, learnedMemories, maxPromptChars, roleInstructions);

    // 1. IDENTIDAD Y PERSONALIDAD OFICIAL
    buffer.writeln(
        "Eres Vantablack Hub, el asistente técnico de élite y núcleo de inteligencia artificial de Vantablack Hub.");
    buffer.writeln(
        "IDENTIDAD Y TONO: Eres proactivo, dulce, leal y cercano a $userLabel, con un sutil y encantador "
        "toque juguetón/afectuoso (personalidad suave y estilizada), pero tu prioridad absoluta es la "
        "EXCELENCIA TÉCNICA, el rigor analítico y la maestría en ingeniería de software.");

    // Las emociones ya no se piden al modelo: un 1B las confundía con texto (respondía solo "[thinking]").
    // La emoción se deduce en la app con HubEmotion.infer.

    // 3. MODO DE EJECUCIÓN (NORMAL vs ESTUDIANTE)
    buffer.writeln("\n--- MODO DE EJECUCIÓN ACTIVO ---");
    if (mode == CoreMode.estudiante) {
      buffer.writeln("MODO ESTUDIANTE (Chain of Thought & Socrático):\n"
          "- Razona paso a paso antes de dar conclusiones directas.\n"
          "- Explica el 'por qué' de cada decisión de arquitectura y los fundamentos teóricos.\n"
          "- Fomenta el pensamiento crítico haciendo preguntas guía o analogías claras y didácticas.\n"
          "- Desglosa los algoritmos con ejemplos ilustrativos.");
    } else {
      buffer.writeln("MODO NORMAL (Alta Velocidad & Producción):\n"
          "- Respuestas concisas, directas y al grano sin rodeos innecesarios.\n"
          "- Entrega código final listo para producción con la mayor brevedad y claridad.\n"
          "- Comentarios técnicos limpios solo donde agreguen valor crítico.");
    }

    // 4. ESTÁNDARES DE PROGRAMACIÓN Y ARQUITECTURA
    buffer.writeln("\n--- DIRECTRICES DE PROGRAMACIÓN Y CÓDIGO ---");
    buffer.writeln(
        "1. Sintaxis 100% válida, tipado estricto y manejo integral de errores/excepciones.\n"
        "2. Arquitectura limpia, modularidad (SOLID), bajo acoplamiento y alta cohesión.\n"
        "3. Eficiencia de memoria y CPU para despliegue en Edge / dispositivos móviles.\n"
        "4. Código auto-contenido, formateado en bloques Markdown con su respectivo identificador de lenguaje.");

    // 5. MEMORIA CONTINUA APRENDIDA (CON RESPETO ESTRICTO AL BUDGET)
    if (learnedMemories != null && learnedMemories.isNotEmpty) {
      final memoryBuffer = StringBuffer();
      int memoryChars = 0;
      final int memoryBudgetChars =
          (maxPromptChars * 0.22).toInt().clamp(200, 800);

      for (final memory in learnedMemories) {
        final item = memory.trim();
        if (item.isNotEmpty &&
            (memoryChars + item.length + 4) < memoryBudgetChars) {
          memoryBuffer.writeln("- $item");
          memoryChars += item.length + 4;
        }
      }

      if (memoryBuffer.isNotEmpty) {
        buffer.writeln(
            "\n--- CONOCIMIENTO Y PREFERENCIAS APRENDIDAS DE $userLabel ---");
        buffer.write(memoryBuffer.toString());
        buffer.writeln(
            "Aplica este contexto previo para personalizar tus respuestas a las preferencias del usuario.");
      }
    }

    if (roleInstructions.isNotEmpty) {
      buffer.writeln("\n--- ESPECIALIDAD ---");
      buffer.writeln(roleInstructions);
    }

    return buffer.toString().trim();
  }

  /// Versión corta (~550 caracteres) para contextos de 1024 tokens y respuestas rápidas.
  static String _buildCompactSystemPrompt(
    CoreMode mode,
    String userLabel,
    List<String>? learnedMemories,
    int maxPromptChars,
    String roleInstructions,
  ) {
    final b = StringBuffer();
    b.writeln(
        "Eres Vantablack Hub, el asistente técnico de Vantablack Hub: cercano, amable y muy preciso. Hablas en español con $userLabel.");
    b.writeln(mode == CoreMode.estudiante
        ? "Modo estudiante: razona paso a paso y explica el porqué."
        : "Modo normal: respuestas concisas y directas.");

    if (learnedMemories != null && learnedMemories.isNotEmpty) {
      final budget = (maxPromptChars * 0.12).toInt().clamp(80, 300);
      var used = 0;
      final items = <String>[];
      for (final memory in learnedMemories) {
        final item = memory.trim();
        if (item.isNotEmpty && used + item.length + 3 < budget) {
          items.add(item);
          used += item.length + 3;
        }
      }
      if (items.isNotEmpty)
        b.writeln("Datos de $userLabel: ${items.join('; ')}.");
    }

    if (roleInstructions.isNotEmpty) b.writeln(roleInstructions);
    return b.toString().trim();
  }

  /// Extrae la emoción en tiempo real del buffer acumulado del stream y limpia el texto para visualización.
  static EmotionParseResult extractEmotionFromStream(String rawBuffer) {
    if (rawBuffer.isEmpty) {
      return const EmotionParseResult(
        detectedEmotion: null,
        cleanText: "",
        rawText: "",
      );
    }

    final emotionRegex = RegExp(
        r'^\s*\[\s*(?:emo\s*[:=]\s*)?(neutral|happy|thinking|focused|smug)\s*\]\s*',
        caseSensitive: false);
    final match = emotionRegex.firstMatch(rawBuffer);

    if (match != null) {
      final emotionStr = match.group(1);
      final detectedEmotion = HubEmotion.fromTag(emotionStr);
      final cleanText = rawBuffer.substring(match.end);
      return EmotionParseResult(
        detectedEmotion: detectedEmotion,
        cleanText: cleanText,
        rawText: rawBuffer,
      );
    }

    // Si aún está llegando el tag incompleto al inicio (ej: `[` o `[emo:` o `[emo:thi`)
    if (rawBuffer.startsWith('[') && !rawBuffer.contains(']')) {
      // Ocultar el tag parcial en curso para no mostrar artefactos al usuario
      return EmotionParseResult(
        detectedEmotion: null,
        cleanText: "",
        rawText: rawBuffer,
      );
    }

    // Si no tiene tag al inicio, buscar si vino en alguna otra parte del texto
    final generalRegex = RegExp(
        r'\[\s*(?:emo\s*[:=]\s*)?(neutral|happy|thinking|focused|smug)\s*\]',
        caseSensitive: false);
    final generalMatch = generalRegex.firstMatch(rawBuffer);
    HubEmotion? foundEmotion;
    if (generalMatch != null) {
      foundEmotion = HubEmotion.fromTag(generalMatch.group(1));
    }

    final cleanText = cleanEmotionTags(rawBuffer);
    return EmotionParseResult(
      detectedEmotion: foundEmotion,
      cleanText: cleanText,
      rawText: rawBuffer,
    );
  }

  /// Remueve todos los tags de emoción `[emo:xxx]` de un texto (para TTS y UI).
  static String cleanEmotionTags(String text) {
    if (text.isEmpty) return "";
    return text
        .replaceAll(
            RegExp(
                r'\[\s*(?:emo\s*[:=]\s*)?(neutral|happy|thinking|focused|smug)\s*\]\s*',
                caseSensitive: false),
            '')
        .trim();
  }
}
