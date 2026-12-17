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

  test(
      'candidatos a título: los más largos primero y sin palabras vacías sueltas',
      () {
    final c =
        WikiSearch.titleCandidates('¿Quién escribió Don Quijote de la Mancha?');
    expect(c, contains('don quijote de la mancha'));
    expect(
        c.indexOf('don quijote de la mancha'), lessThan(c.indexOf('quijote')));
    expect(c, isNot(contains('de')));
    expect(c.any((e) => e.endsWith(' de') || e.endsWith(' la')), isFalse);
    expect(WikiSearch.titleCandidates('Háblame de Simón Bolívar'),
        contains('simon bolivar'));
    expect(WikiSearch.titleCandidates('¿Qué es?'), isEmpty);
  });

  // Paquete real (formato 2). Ruta en WIKIPACK_TEST_DB; si no está definida, estas pruebas se omiten.
  final dbPath = Platform.environment['WIKIPACK_TEST_DB'];
  group('paquete real', () {
    String top(String q) => WikiSearch.searchSync(dbPath!, q).first.title;

    test('el artículo que se pregunta sale primero', () {
      expect(top('¿Cuál es la capital de Mongolia?'), 'Wikipedia: Mongolia');
      expect(top('Háblame de Simón Bolívar'), 'Wikipedia: Simón Bolívar');
      expect(top('¿Quién escribió Don Quijote de la Mancha?'),
          'Wikipedia: Don Quijote de la Mancha');
      expect(top('¿Qué es un agujero negro?'), 'Wikipedia: Agujero negro');
      expect(top('¿En qué año cayó el Muro de Berlín?'),
          'Wikipedia: Muro de Berlín');
    });

    test('el pasaje trae el dato pedido y la URL es de Wikipedia', () {
      final r =
          WikiSearch.searchSync(dbPath!, '¿Cuántos habitantes tiene Madrid?');
      expect(r.first.url, 'https://es.wikipedia.org/wiki/Madrid');
      expect(r.first.snippet.length, greaterThan(100));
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
