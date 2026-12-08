import 'web_search_service.dart';

/// Quita del inicio de la respuesta la línea de fuente que los modelos pequeños suelen
/// repetir (`[2] Título (dominio)`) en lugar de citarla.
///
/// Medido con los modelos reales: Llama 3.2 1B empezaba así en 2 de 3 respuestas y Qwen 0.5B
/// en 1 de 3, aunque el dato de la respuesta era correcto. Cambiar la instrucción del prompt
/// empeoró el resultado, por eso se corrige aquí de forma determinista.
class SourceEchoFilter {
  /// La línea es exactamente como `WebSearchService.buildContext` escribe una fuente.
  static bool _isSourceLine(String line, Set<String> domains) {
    final m = RegExp(r'\(([^()\n]+)\)\s*$').firstMatch(line.trim());
    if (m == null) return false;
    return domains.contains(m.group(1)!.trim().toLowerCase());
  }

  /// [isFinal] en false se usa mientras llega el texto: si empieza como una fuente y aún no
  /// terminó la primera línea, no se muestra todavía (para que no parpadee).
  static String clean(String text, List<WebSource> sources, {bool isFinal = true}) {
    if (sources.isEmpty || text.isEmpty) return text;
    final domains = sources.map((s) => s.domain.toLowerCase()).where((d) => d.isNotEmpty).toSet();
    if (domains.isEmpty) return text;

    final lines = text.split('\n');
    var start = 0;
    var removed = false;
    while (start < lines.length) {
      final line = lines[start];
      if (line.trim().isEmpty && removed) {
        start++;
        continue;
      }
      final isLast = start == lines.length - 1;
      final startsLikeSource = RegExp(r'^\s*\[\d+\]\s').hasMatch(line);
      if (!isFinal && isLast && startsLikeSource) {
        // La primera línea todavía está llegando: se espera a ver si es una fuente repetida.
        return start == 0 ? '' : lines.sublist(start).join('\n').trimLeft();
      }
      // Es una repetición si tiene el formato de una fuente y empieza con [n], o es la primera línea
      // (sin corchetes) y la respuesta continúa después.
      final isEcho = _isSourceLine(line, domains) && (startsLikeSource || (start == 0 && lines.length > 1));
      if (isEcho) {
        removed = true;
        start++;
        continue;
      }
      break;
    }
    final cleaned = lines.sublist(start).join('\n').trimLeft();
    // Si toda la respuesta era la línea repetida, es mejor mostrarla que dejar el mensaje vacío.
    return cleaned.isEmpty && isFinal ? text : cleaned;
  }
}
