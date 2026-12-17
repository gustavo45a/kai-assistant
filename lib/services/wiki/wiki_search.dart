import 'dart:convert';
import 'dart:io';
import 'package:sqlite3/sqlite3.dart';
import '../orchestrator/web_search_service.dart' show WebSource;

/// Lógica de la Wikipedia sin conexión: de la pregunta a las palabras clave, de las palabras clave a los
/// artículos del paquete (SQLite FTS5) y de ahí a los pasajes que se le dan al modelo.
class WikiSearch {
  WikiSearch._();

  static const Set<String> _stop = {
    'a',
    'al',
    'algo',
    'algunos',
    'ante',
    'antes',
    'aqui',
    'asi',
    'aun',
    'aunque',
    'bien',
    'cada',
    'casi',
    'como',
    'con',
    'contra',
    'cual',
    'cuales',
    'cuando',
    'cuanto',
    'cuantos',
    'cuanta',
    'cuantas',
    'de',
    'del',
    'desde',
    'donde',
    'dos',
    'el',
    'ella',
    'ellas',
    'ellos',
    'en',
    'entre',
    'era',
    'eran',
    'eres',
    'es',
    'esa',
    'esas',
    'ese',
    'eso',
    'esos',
    'esta',
    'estaba',
    'estan',
    'estar',
    'este',
    'esto',
    'estos',
    'fue',
    'fueron',
    'ha',
    'han',
    'hasta',
    'hay',
    'la',
    'las',
    'le',
    'les',
    'lo',
    'los',
    'mas',
    'me',
    'mi',
    'mis',
    'mucho',
    'muy',
    'ni',
    'no',
    'nos',
    'o',
    'os',
    'otra',
    'otro',
    'para',
    'pero',
    'poco',
    'por',
    'porque',
    'que',
    'quien',
    'quienes',
    'se',
    'sea',
    'ser',
    'si',
    'sin',
    'sobre',
    'son',
    'su',
    'sus',
    'tambien',
    'tan',
    'te',
    'tiene',
    'tienen',
    'todo',
    'todos',
    'tu',
    'tus',
    'un',
    'una',
    'uno',
    'unos',
    'y',
    'ya',
    'yo',
    'dime',
    'explica',
    'explicame',
    'dame',
    'cuentame',
    'hablame',
    'sabes',
    'puedes',
    'podrias',
    'favor',
  };

  static const Map<String, String> _fold = {
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
  };

  /// Minúsculas y sin acentos.
  static String fold(String s) {
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      b.write(_fold[c] ?? c);
    }
    return b.toString();
  }

  /// Palabras clave de una pregunta (sin acentos, sin palabras vacías, sin repetidas).
  static List<String> keywords(String question) {
    final out = <String>[];
    for (final m
        in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(question)) {
      final w = fold(m.group(0)!);
      if (w.length < 2 || _stop.contains(w) || out.contains(w)) continue;
      out.add(w);
    }
    return out;
  }

  /// ¿Parece una pregunta de datos (conviene mirar en Wikipedia)? Evita saludos, código y cálculos.
  static bool looksFactual(String prompt) {
    final t = fold(prompt.trim());
    if (t.length < 8) return false;
    if (t.contains('```') ||
        RegExp(r'[{};]|\bdef\b|\bfunction\b|\bclass\b|\bimport\b').hasMatch(t))
      return false;
    if (RegExp(r'^[\d\s+\-*/().,=^%]+$').hasMatch(t)) return false;
    final ask = RegExp(
        r'\b(que|quien|quienes|cuando|donde|cual|cuales|cuanto|cuantos|cuantas|como se llama|por que|de donde|en que anio|capital|significa|significado|definicion|historia|biografia|origen|inventor|inventó|descubri|fundad|poblacion|habitantes|autor|escribio|nacio|murio)\b');
    final tell = RegExp(
        r'\b(habla(me)? de|cuenta(me)? (sobre|de)|explica(me)?|dime (sobre|algo)|informacion (sobre|de)|que es|quien fue|quien es)\b');
    return prompt.contains('?') || ask.hasMatch(t) || tell.hasMatch(t);
  }

  /// Expresión FTS5 con las palabras clave: primero todas (AND); si hay pocos resultados, cualquiera (OR).
  static String ftsExpr(List<String> words, {required bool all}) => words
      .map((w) => '"${w.replaceAll('"', '')}"')
      .join(all ? ' AND ' : ' OR ');

  /// Posibles títulos de artículo dentro de la pregunta: grupos de 1 a 6 palabras seguidas (sin acentos),
  /// los más largos primero. No terminan en palabra vacía ("de", "la"…) ni son solo palabras vacías.
  static List<String> titleCandidates(String question) {
    final words = [
      for (final m
          in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(question))
        fold(m.group(0)!)
    ];
    final out = <String>[];
    for (var n = words.length < 6 ? words.length : 6; n >= 1; n--) {
      for (var i = 0; i + n <= words.length; i++) {
        final g = words.sublist(i, i + n);
        if (_stop.contains(g.last) || g.every(_stop.contains)) continue;
        if (n == 1 && g.first.length < 3) continue;
        final c = g.join(' ');
        if (!out.contains(c)) out.add(c);
        if (out.length >= 40) return out;
      }
    }
    return out;
  }

  /// Elige los párrafos del artículo que más palabras clave contienen (en orden de aparición).
  static String passages(String text, List<String> words,
      {int paragraphs = 2, int maxChars = 650}) {
    final paras =
        text.split('\n\n').where((p) => p.trim().length > 60).toList();
    if (paras.isEmpty)
      return text.length > maxChars
          ? '${text.substring(0, maxChars).trim()}…'
          : text.trim();
    final idx = List<int>.generate(paras.length, (i) => i);
    int score(int i) {
      final f = fold(paras[i]);
      var s = 0;
      for (final w in words) {
        if (f.contains(w)) s++;
      }
      return s;
    }

    idx.sort((a, b) {
      final d = score(b) - score(a);
      return d != 0 ? d : a - b;
    });
    final keep = idx.take(paragraphs).toList()..sort();
    return keep
        .map((i) => paras[i].length > maxChars
            ? '${paras[i].substring(0, maxChars).trim()}…'
            : paras[i].trim())
        .join(' … ');
  }

  static String urlFor(String title) =>
      'https://es.wikipedia.org/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}';

  /// Busca en el paquete [dbPath] y devuelve hasta [limit] fuentes con sus pasajes. Es síncrona (SQLite):
  /// llámala desde un isolate.
  static List<WebSource> searchSync(String dbPath, String question,
      {int limit = 3}) {
    final words = keywords(question);
    if (words.isEmpty) return const [];
    final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
    try {
      final ids = <int>[];
      void run(String expr) {
        final rs = db.select(
            'SELECT rowid FROM f WHERE f MATCH ? ORDER BY bm25(f, 10.0, 1.0) LIMIT ?',
            [expr, limit * 3]);
        for (final r in rs) {
          final id = r['rowid'] as int;
          if (!ids.contains(id)) ids.add(id);
        }
      }

      // 1) Artículos cuyo título es justo lo que se pregunta ("Mongolia", "Simón Bolívar"). Si hay varios,
      //    gana el que más encaja con el resto de las palabras (bm25); así "capital de Mongolia" prefiere
      //    "Mongolia" a "Capital".
      final cands = titleCandidates(question);
      if (cands.isNotEmpty) {
        final marks = List.filled(cands.length, '?').join(',');
        final exact = <int>[];
        for (final r
            in db.select('SELECT id FROM a WHERE norm IN ($marks)', cands)) {
          exact.add(r['id'] as int);
        }
        if (exact.isNotEmpty) {
          final idMarks = List.filled(exact.length, '?').join(',');
          final ranked = db.select(
            'SELECT rowid FROM f WHERE f MATCH ? AND rowid IN ($idMarks) ORDER BY bm25(f, 10.0, 1.0) LIMIT 2',
            [ftsExpr(words, all: false), ...exact],
          );
          for (final r in ranked) {
            ids.add(r['rowid'] as int);
          }
          // Los que ninguna palabra clave respalda en el índice van detrás, por orden de aparición.
          for (final id in exact) {
            if (ids.length >= 2) break;
            if (!ids.contains(id)) ids.add(id);
          }
        }
      }
      // 2) Búsqueda por texto: todas las palabras (AND) y, si faltan resultados, cualquiera (OR).
      if (words.length > 1) run(ftsExpr(words, all: true));
      if (ids.length < limit) run(ftsExpr(words, all: false));
      final out = <WebSource>[];
      for (final id in ids.take(limit)) {
        final meta =
            db.select('SELECT title, block, idx FROM a WHERE id = ?', [id]);
        if (meta.isEmpty) continue;
        final title = meta.first['title'] as String;
        final blk = db.select(
            'SELECT data FROM blocks WHERE id = ?', [meta.first['block']]);
        if (blk.isEmpty) continue;
        final articles = utf8
            .decode(ZLibDecoder().convert(blk.first['data'] as List<int>))
            .split('\u0000');
        final i = meta.first['idx'] as int;
        if (i >= articles.length) continue;
        out.add(WebSource(
            title: 'Wikipedia: $title',
            url: urlFor(title),
            snippet: passages(articles[i], words)));
      }
      return out;
    } finally {
      db.dispose();
    }
  }

  /// Datos del paquete (artículos, fecha) leídos de la tabla `meta`; null si no es un paquete válido.
  static Map<String, String>? readMeta(String dbPath) {
    try {
      final db = sqlite3.open(dbPath, mode: OpenMode.readOnly);
      try {
        final rs = db.select('SELECT key, value FROM meta');
        final m = {
          for (final r in rs) r['key'] as String: r['value'] as String
        };
        return m['format'] == '2' ? m : null;
      } finally {
        db.dispose();
      }
    } catch (_) {
      return null;
    }
  }
}
