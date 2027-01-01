import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/orchestrator/web_search_service.dart';

class _FakeProvider implements SearchProvider {
  final String _name;
  final Future<List<WebSource>> Function() _run;
  int calls = 0;

  _FakeProvider(this._name, this._run);

  @override
  String get name => _name;

  @override
  Future<List<WebSource>> search(String query, {int limit = 4}) {
    calls++;
    return _run();
  }
}

const _source = WebSource(
    title: 'Mongolia',
    url: 'https://es.wikipedia.org/wiki/Mongolia',
    snippet: 'Su capital es Ulán Bator.');

void main() {
  group('DuckDuckGoProvider.parse (respuesta real)', () {
    final html = File('test/orchestrator/fixtures/duckduckgo_results.html')
        .readAsStringSync();

    test('extrae título, enlace directo y fragmento sin etiquetas', () {
      final results = DuckDuckGoProvider.parse(html);
      expect(results.length, 3);
      expect(results.first.title, 'Flutter - Build apps for any screen');
      expect(results.first.url, 'https://flutter.dev/');
      expect(results.first.snippet,
          startsWith('Flutter is an open-source framework'));
      expect(results.first.snippet, isNot(contains('<b>')));
      expect(results.first.domain, 'flutter.dev');
    });

    test('respeta el límite', () {
      expect(DuckDuckGoProvider.parse(html, limit: 2).length, 2);
    });

    test(
        'resuelve enlaces envueltos en duckduckgo.com/l/?uddg= y descarta anuncios',
        () {
      const wrapped = '''
<div class="result results_links results_links_deep web-result ">
  <h2 class="result__title"><a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fdart.dev%2Fguides&amp;rut=abc">Dart &amp; guías</a></h2>
  <a class="result__snippet" href="x">Guías de <b>Dart</b> &quot;oficiales&quot;</a>
</div>
<div class="result results_links result--ad">
  <h2 class="result__title"><a rel="nofollow" class="result__a" href="https://duckduckgo.com/y.js?ad_domain=x.com">Anuncio</a></h2>
</div>
''';
      final results = DuckDuckGoProvider.parse(wrapped);
      expect(results.length, 1);
      expect(results.single.url, 'https://dart.dev/guides');
      expect(results.single.title, 'Dart & guías');
      expect(results.single.snippet, 'Guías de Dart "oficiales"');
    });

    test('una página sin resultados da lista vacía', () {
      expect(
          DuckDuckGoProvider.parse('<html><body>Nada</body></html>'), isEmpty);
    });
  });

  group('WikipediaProvider.parse (respuesta real)', () {
    test('convierte la búsqueda en fuentes con enlace al artículo', () {
      final body = File('test/orchestrator/fixtures/wikipedia_search.json')
          .readAsStringSync();
      final results = WikipediaProvider.parse(body);
      expect(results.length, 3);
      expect(results.last.title, 'Mongolia');
      expect(results.last.url, 'https://es.wikipedia.org/wiki/Mongolia');
      expect(results.last.snippet, isNot(contains('<span')));
      expect(results.last.snippet, contains('capital'));
    });

    test('codifica los espacios y tildes del título en el enlace', () {
      const body =
          '{"query":{"search":[{"title":"Ciudad de México","snippet":"x"}]}}';
      expect(WikipediaProvider.parse(body).single.url,
          'https://es.wikipedia.org/wiki/Ciudad_de_M%C3%A9xico');
    });
  });

  group('WebSearchService', () {
    test('usa el primer proveedor que devuelva resultados', () async {
      final a = _FakeProvider('A', () async => [_source]);
      final b = _FakeProvider('B', () async => [_source]);
      final outcome =
          await WebSearchService.custom([a, b]).search('capital de Mongolia');
      expect(outcome.provider, 'A');
      expect(b.calls, 0);
    });

    test('pasa al respaldo si el primero falla', () async {
      final a = _FakeProvider('A', () async => throw Exception('HTTP 202'));
      final b = _FakeProvider('B', () async => [_source]);
      final outcome =
          await WebSearchService.custom([a, b]).search('capital de Mongolia');
      expect(outcome.provider, 'B');
      expect(outcome.hasResults, isTrue);
    });

    test('reintenta una vez ante un fallo de red momentáneo', () async {
      var calls = 0;
      final flaky = _FakeProvider('A', () async {
        calls++;
        if (calls == 1) throw Exception('HTTP 400');
        return [_source];
      });
      final outcome =
          await WebSearchService.custom([flaky]).search('capital de Mongolia');
      expect(outcome.provider, 'A');
      expect(flaky.calls, 2);
    });

    test('no reintenta indefinidamente: máximo dos intentos por proveedor',
        () async {
      final broken = _FakeProvider('A', () async => throw Exception('caído'));
      await WebSearchService.custom([broken]).search('x');
      expect(broken.calls, 2);
    });

    test('un proveedor sin resultados no se reintenta', () async {
      final empty = _FakeProvider('A', () async => []);
      await WebSearchService.custom([empty]).search('x');
      expect(empty.calls, 1);
    });

    test('un tiempo agotado no se reintenta', () async {
      final slow = _FakeProvider('lento',
          () => Future.delayed(const Duration(seconds: 2), () => [_source]));
      await WebSearchService.custom([slow],
              timeout: const Duration(milliseconds: 50))
          .search('x');
      expect(slow.calls, 1);
    });

    test('si todos fallan devuelve un error legible y no lanza excepción',
        () async {
      final a = _FakeProvider('A', () async => throw Exception('boom'));
      final b = _FakeProvider('B', () async => []);
      final outcome = await WebSearchService.custom([a, b]).search('algo');
      expect(outcome.hasResults, isFalse);
      expect(outcome.error, isNotEmpty);
    });

    test('un proveedor que se cuelga se corta por tiempo', () async {
      final slow = _FakeProvider('lento',
          () => Future.delayed(const Duration(seconds: 5), () => [_source]));
      final fast = _FakeProvider('rápido', () async => [_source]);
      final outcome = await WebSearchService.custom([slow, fast],
              timeout: const Duration(milliseconds: 100))
          .search('x');
      expect(outcome.provider, 'rápido');
    });

    test('una consulta vacía no llama a ningún proveedor', () async {
      final a = _FakeProvider('A', () async => [_source]);
      final outcome = await WebSearchService.custom([a]).search('   ');
      expect(a.calls, 0);
      expect(outcome.error, isNotEmpty);
    });
  });

  group('contexto para el modelo', () {
    test('numera las fuentes y respeta el límite de caracteres', () {
      final many = List.generate(
        6,
        (i) => WebSource(
            title: 'Título $i',
            url: 'https://www.sitio$i.com/a',
            snippet: 'x' * 300),
      );
      final ctx = WebSearchService.buildContext(many, maxChars: 700);
      expect(ctx, startsWith('[1] Título 0 (sitio0.com)'));
      expect(ctx.length, lessThanOrEqualTo(700));
      expect(ctx, isNot(contains('[6]')));
    });

    test('las fuentes se guardan y recuperan como JSON', () {
      final decoded = WebSource.decodeList(WebSource.encodeList([_source]));
      expect(decoded.single.title, 'Mongolia');
      expect(WebSource.decodeList('no es json'), isEmpty);
      expect(WebSource.decodeList(null), isEmpty);
    });
  });
}
