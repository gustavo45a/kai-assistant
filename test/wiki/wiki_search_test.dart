import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/wiki/wiki_search.dart';

/// Paquete de muestra (si existe) para probar la búsqueda real. Ruta en la variable WIKIPACK_TEST_DB.
void main() {
  group('palabras clave', () {
    test('quita palabras vacías y acentos', () {
      expect(WikiSearch.keywords('¿Cuál es la capital de Mongolia?'),
          ['capital', 'mongolia']);
      expect(WikiSearch.keywords('Háblame de Ulán Bator'), ['ulan', 'bator']);
      expect(WikiSearch.fold('Ñandú ÁÉÍÓÚ'), 'nandu aeiou');
    });

    test('no repite palabras', () {
      expect(WikiSearch.keywords('perro perro Perro'), ['perro']);
    });
  });

  group('¿es una pregunta de datos?', () {
    test('preguntas y peticiones de información, sí', () {
      for (final q in [
        '¿Quién descubrió América?',
        'Háblame de la fotosíntesis',
        'cual es la capital de Francia',
        'Qué es un agujero negro'
      ]) {
        expect(WikiSearch.looksFactual(q), isTrue, reason: q);
      }
    });

    test('saludos, código y cálculos, no', () {
      for (final q in [
        'hola',
        'gracias!',
        'def suma(a, b): return a + b',
        '2 + 2 * 5',
        'escribe una función en dart { }'
      ]) {
        expect(WikiSearch.looksFactual(q), isFalse, reason: q);
      }
    });
  });

  test('expresión FTS: AND y OR', () {
    expect(WikiSearch.ftsExpr(['capital', 'mongolia'], all: true),
        '"capital" AND "mongolia"');
    expect(WikiSearch.ftsExpr(['capital', 'mongolia'], all: false),
        '"capital" OR "mongolia"');
  });

  test('pasajes: elige los párrafos con más palabras clave', () {
    const text =
        'Introducción larga sobre un tema general que no habla de nada concreto en particular aquí.\n\n'
        'Mongolia tiene como capital a Ulán Bator, la ciudad más poblada del país entero y sede del gobierno.\n\n'
        'Otro párrafo de relleno sin relación con la pregunta que se está haciendo en este momento.';
    final p = WikiSearch.passages(text, ['capital', 'mongolia'], paragraphs: 1);
    expect(p, contains('Ulán Bator'));
    expect(p, isNot(contains('relleno')));
  });

  test('la URL apunta al artículo de Wikipedia en español', () {
    expect(WikiSearch.urlFor('Ulán Bator'),
        'https://es.wikipedia.org/wiki/Ul%C3%A1n_Bator');
  });

  final dbPath = Platform.environment['WIKIPACK_TEST_DB'];
  group('paquete real', () {
    test('encuentra el artículo correcto', () {
      final r =
          WikiSearch.searchSync(dbPath!, '¿Qué es la regla del paralelogramo?');
      expect(r, isNotEmpty);
      expect(r.first.title, 'Wikipedia: Regla del paralelogramo');
      expect(r.first.snippet, contains('paralelogramo'));
      expect(r.first.url, startsWith('https://es.wikipedia.org/wiki/'));
    });

    test('sin coincidencias devuelve vacío', () {
      expect(WikiSearch.searchSync(dbPath!, 'xqzvwk plmnbv'), isEmpty);
    });

    test('lee los datos del paquete', () {
      final m = WikiSearch.readMeta(dbPath!);
      expect(m, isNotNull);
      expect(m!['format'], '2');
    });
  },
      skip: dbPath == null
          ? 'defina WIKIPACK_TEST_DB para probar con un paquete real'
          : false);
}
