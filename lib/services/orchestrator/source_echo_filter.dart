import 'web_search_service.dart';

/// Quita del inicio de la respuesta el bloque de fuentes que los modelos pequeños suelen
/// copiar (`[2] Título (dominio)` y el resumen que va debajo) en lugar de citarlo.
///
/// Medido con los modelos reales: Llama 3.2 1B empezaba así en 2 de 3 respuestas y Qwen 0.5B
/// en 1 de 3, aunque el dato de la respuesta era correcto. Cambiar la instrucción del prompt
/// empeoró el resultado, por eso se corrige aquí de forma determinista.
///
/// En el celular el modelo llegó a copiar el bloque entero (títulos y resúmenes de varias
/// fuentes). Si no queda nada más que ese eco, se responde con el resumen de la primera fuente.
class SourceEchoFilter {
  static String _norm(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  /// La línea es exactamente como `WebSearchService.buildContext` escribe una fuente.
  static bool _isSourceLine(String line, Set<String> domains) {
    final m = RegExp(r'\(([^()\n]+)\)\s*$').firstMatch(line.trim());
    if (m == null) return false;
    return domains.contains(m.group(1)!.trim().toLowerCase());
  }

  static String _snippetKey(WebSource s) =>
      _norm(s.snippet).replaceAll('…', '').trim();

  /// La línea es (el inicio de) el resumen de alguna fuente.
  static bool _isSnippetLine(String line, List<String> snippets) {
    final n = _norm(line).replaceAll('…', '').trim();
    if (n.isEmpty) return false;
    if (n == '(sin descripción)') return true;
    if (n.length < 12) return false;
    return snippets
        .any((s) => s.length >= 12 && (s.startsWith(n) || n.startsWith(s)));
  }

  /// [isFinal] en false se usa mientras llega el texto: si lo último es un fragmento de línea que
  /// podría ser parte del eco, no se muestra todavía (para que no parpadee).
  static String clean(String text, List<WebSource> sources,
      {bool isFinal = true}) {
    if (sources.isEmpty || text.isEmpty) return text;
    final domains = sources
        .map((s) => s.domain.toLowerCase())
        .where((d) => d.isNotEmpty)
        .toSet();
    if (domains.isEmpty) return text;
    final snippets =
        sources.map(_snippetKey).where((s) => s.isNotEmpty).toList();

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
      if (!isFinal && isLast) {
        // La línea todavía está llegando: se espera a ver si es parte del eco.
        final n = _norm(line);
        final couldBeSnippet = removed &&
            n.isNotEmpty &&
            snippets.any((s) => s.startsWith(n) || n.startsWith(s));
        if (startsLikeSource || couldBeSnippet) {
          // Todo lo anterior ya era eco, así que por ahora no hay nada que mostrar.
          return '';
        }
      }
      // Es eco si tiene el formato de una fuente y empieza con [n], o es la primera línea
      // (sin corchetes) y la respuesta continúa después; o es el resumen que sigue a una fuente repetida.
      final isHeader = _isSourceLine(line, domains) &&
          (startsLikeSource || (start == 0 && lines.length > 1));
      final isSnippet = removed && _isSnippetLine(line, snippets);
      if (isHeader || isSnippet) {
        removed = true;
        start++;
        continue;
      }
      break;
    }
    final cleaned = lines.sublist(start).join('\n').trimLeft();
    if (cleaned.isEmpty && isFinal) {
      // Todo era eco: se resume la primera fuente que tenga contenido en vez de mostrar el bloque crudo.
      if (removed) {
        final first = sources.firstWhere((s) => s.snippet.trim().isNotEmpty,
            orElse: () => sources.first);
        final snippet = first.snippet.trim();
        if (snippet.isNotEmpty)
          return 'Según ${first.domain} [${sources.indexOf(first) + 1}]: $snippet';
      }
      return text;
    }
    return cleaned;
  }
}
