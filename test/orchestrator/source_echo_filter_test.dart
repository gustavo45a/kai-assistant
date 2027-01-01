import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/orchestrator/source_echo_filter.dart';
import 'package:vantablack_hub/services/orchestrator/web_search_service.dart';

const _sources = [
  WebSource(
      title: 'Mongolia - Wikipedia, la enciclopedia libre',
      url: 'https://es.wikipedia.org/wiki/Mongolia',
      snippet: 'x'),
  WebSource(
      title: 'Flutter Versions',
      url: 'https://www.flutterreleases.com/',
      snippet: 'y'),
];

void main() {
  test(
      'quita la línea de fuente repetida al inicio (caso real de Llama 3.2 1B)',
      () {
    const raw =
        '[1] Mongolia - Wikipedia, la enciclopedia libre (es.wikipedia.org)\n\nLa capital de Mongolia es Ulaanbaatar.';
    expect(SourceEchoFilter.clean(raw, _sources),
        'La capital de Mongolia es Ulaanbaatar.');
  });

  test(
      'quita también la versión sin corchetes y varias líneas repetidas seguidas',
      () {
    const raw =
        'Flutter Versions (flutterreleases.com)\n[1] Mongolia - Wikipedia, la enciclopedia libre (es.wikipedia.org)\nLa última versión es la 3.50.2 [2].';
    expect(SourceEchoFilter.clean(raw, _sources),
        'La última versión es la 3.50.2 [2].');
  });

  test('una cita normal dentro de la respuesta no se toca', () {
    const raw = 'La capital es Ulán Bator [1], según Wikipedia.';
    expect(SourceEchoFilter.clean(raw, _sources), raw);
  });

  test('un paréntesis que no es un dominio de las fuentes no se toca', () {
    const raw =
        '[1] Ulán Bator (capital de Mongolia)\nEs la ciudad más grande.';
    expect(SourceEchoFilter.clean(raw, _sources), raw);
  });

  test(
      'si toda la respuesta era la línea repetida se conserva (mejor que un mensaje vacío)',
      () {
    const raw = 'Flutter Versions (flutterreleases.com)';
    expect(SourceEchoFilter.clean(raw, _sources), raw);
  });

  group('eco del bloque completo de fuentes (caso real en la tablet)', () {
    const sources = [
      WebSource(
          title: 'Ulán Bator - Wikipedia, la enciclopedia libre',
          url: 'https://es.wikipedia.org/wiki/Ul%C3%A1n_Bator',
          snippet:
              'Ulán Bator es la capital y ciudad más poblada de Mongolia.'),
      WebSource(
          title: 'Ulaanbaatar - Wikipedia',
          url: 'https://en.wikipedia.org/wiki/Ulaanbaatar',
          snippet: 'Ulaanbaatar is the capital and largest city of Mongolia.'),
    ];
    const echo =
        '[1] Ulán Bator - Wikipedia, la enciclopedia libre (es.wikipedia.org)\n'
        'Ulán Bator es la capital y ciudad más poblada de Mongolia.\n\n'
        '[2] Ulaanbaatar - Wikipedia (en.wikipedia.org)\n'
        'Ulaanbaatar is the capital and largest city of Mongolia.';

    test('si solo copió las fuentes, responde con el resumen de la primera',
        () {
      expect(SourceEchoFilter.clean(echo, sources),
          'Según es.wikipedia.org [1]: Ulán Bator es la capital y ciudad más poblada de Mongolia.');
    });

    test('quita el bloque copiado y conserva la respuesta que viene después',
        () {
      expect(
          SourceEchoFilter.clean(
              '$echo\n\nLa capital de Mongolia es Ulán Bator [1].', sources),
          'La capital de Mongolia es Ulán Bator [1].');
    });

    test('mientras llega, no muestra un resumen a medias', () {
      expect(
          SourceEchoFilter.clean(
              '[1] Ulán Bator - Wikipedia, la enciclopedia libre (es.wikipedia.org)\nUlán Bator es la cap',
              sources,
              isFinal: false),
          '');
    });
  });

  test('sin fuentes no hace nada', () {
    const raw = '[1] algo (es.wikipedia.org)\nTexto';
    expect(SourceEchoFilter.clean(raw, const []), raw);
  });

  test(
      'mientras llega el texto no muestra una primera línea [n] incompleta (evita parpadeos)',
      () {
    expect(
        SourceEchoFilter.clean('[1] Mongolia - Wikip', _sources,
            isFinal: false),
        '');
    expect(
        SourceEchoFilter.clean(
            '[1] Mongolia - Wikipedia, la enciclopedia libre (es.wikipedia.org)\n\nLa capi',
            _sources,
            isFinal: false),
        'La capi');
    expect(SourceEchoFilter.clean('La capital es', _sources, isFinal: false),
        'La capital es');
  });
}
