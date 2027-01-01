import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Resultado de una búsqueda en internet.
class WebSource {
  final String title;
  final String url;
  final String snippet;

  const WebSource(
      {required this.title, required this.url, required this.snippet});

  /// Dominio sin `www.` para mostrarlo como fuente.
  String get domain {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  Map<String, String> toJson() =>
      {'title': title, 'url': url, 'snippet': snippet};

  factory WebSource.fromJson(Map<String, dynamic> json) => WebSource(
        title: (json['title'] ?? '').toString(),
        url: (json['url'] ?? '').toString(),
        snippet: (json['snippet'] ?? '').toString(),
      );

  static String encodeList(List<WebSource> sources) =>
      jsonEncode(sources.map((s) => s.toJson()).toList());

  static List<WebSource> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => WebSource.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}

/// Resultado de buscar con todos los proveedores.
class SearchOutcome {
  final List<WebSource> sources;
  final String? provider;

  /// Motivo legible si no hubo resultados (sin conexión, bloqueo, etc.).
  final String? error;

  const SearchOutcome({this.sources = const [], this.provider, this.error});

  bool get hasResults => sources.isNotEmpty;
}

/// Función que descarga texto; se inyecta para poder probar sin red.
typedef HttpTextFetcher = Future<String> Function(String url,
    {Map<String, String>? form, Map<String, String>? headers});

abstract class SearchProvider {
  String get name;
  Future<List<WebSource>> search(String query, {int limit = 4});
}

/// Utilidades para convertir HTML en texto plano.
class HtmlText {
  static final RegExp _tags = RegExp(r'<[^>]*>');
  static final RegExp _entity = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);');

  static const Map<String, String> _named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'ndash': '–',
    'mdash': '—',
    'hellip': '…',
    'laquo': '«',
    'raquo': '»',
  };

  static String decodeEntities(String text) {
    return text.replaceAllMapped(_entity, (m) {
      final e = m.group(1)!;
      if (e.startsWith('#x')) {
        final code = int.tryParse(e.substring(2), radix: 16);
        return code == null ? m.group(0)! : String.fromCharCode(code);
      }
      if (e.startsWith('#')) {
        final code = int.tryParse(e.substring(1));
        return code == null ? m.group(0)! : String.fromCharCode(code);
      }
      return _named[e] ?? m.group(0)!;
    });
  }

  static String strip(String html) => decodeEntities(html.replaceAll(_tags, ''))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// DuckDuckGo (versión HTML). Hay que usar POST: con GET devuelve una página anti-bots.
class DuckDuckGoProvider implements SearchProvider {
  final HttpTextFetcher _fetch;

  DuckDuckGoProvider(this._fetch);

  @override
  String get name => 'DuckDuckGo';

  @override
  Future<List<WebSource>> search(String query, {int limit = 4}) async {
    final html =
        await _fetch('https://html.duckduckgo.com/html/', form: {'q': query});
    return parse(html, limit: limit);
  }

  static final RegExp _titleLink = RegExp(
      r'<a[^>]*class="[^"]*result__a[^"]*"[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
      dotAll: true);
  static final RegExp _snippet = RegExp(
      r'<(?:a|div)[^>]*class="[^"]*result__snippet[^"]*"[^>]*>(.*?)</(?:a|div)>',
      dotAll: true);

  @visibleForTesting
  static List<WebSource> parse(String html, {int limit = 4}) {
    final results = <WebSource>[];
    final blocks = html.split(RegExp(r'(?=<div class="result[ "])'));
    for (final block in blocks) {
      if (!block.startsWith('<div class="result')) continue;
      // Los anuncios llevan la clase result--ad.
      if (RegExp(r'<div class="result[^"]*result--ad')
          .hasMatch(block.substring(0, block.length.clamp(0, 200)))) continue;

      final link = _titleLink.firstMatch(block);
      if (link == null) continue;
      final url = _resolveUrl(HtmlText.decodeEntities(link.group(1)!));
      if (url == null) continue;
      final title = HtmlText.strip(link.group(2)!);
      if (title.isEmpty) continue;
      final snippet =
          HtmlText.strip(_snippet.firstMatch(block)?.group(1) ?? '');

      results.add(WebSource(title: title, url: url, snippet: snippet));
      if (results.length >= limit) break;
    }
    return results;
  }

  /// DuckDuckGo a veces envuelve el enlace en `//duckduckgo.com/l/?uddg=<url>`; los anuncios usan `y.js`.
  static String? _resolveUrl(String href) {
    var url = href;
    if (url.startsWith('//')) url = 'https:$url';
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.host.endsWith('duckduckgo.com')) {
      if (uri.path.startsWith('/y.js')) return null;
      final target = uri.queryParameters['uddg'];
      if (target == null || target.isEmpty) return null;
      return Uri.tryParse(target)?.hasScheme == true ? target : null;
    }
    return uri.hasScheme && (uri.scheme == 'http' || uri.scheme == 'https')
        ? url
        : null;
  }
}

/// Wikipedia en español, como respaldo cuando DuckDuckGo no responde.
class WikipediaProvider implements SearchProvider {
  final HttpTextFetcher _fetch;

  WikipediaProvider(this._fetch);

  @override
  String get name => 'Wikipedia';

  @override
  Future<List<WebSource>> search(String query, {int limit = 4}) async {
    final uri = Uri.https('es.wikipedia.org', '/w/api.php', {
      'action': 'query',
      'list': 'search',
      'srsearch': query,
      'format': 'json',
      'utf8': '1',
      'srlimit': '$limit',
      'srprop': 'snippet',
    });
    return parse(await _fetch(uri.toString()), limit: limit);
  }

  @visibleForTesting
  static List<WebSource> parse(String body, {int limit = 4}) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final items = (json['query']?['search'] as List?) ?? const [];
    final results = <WebSource>[];
    for (final item in items) {
      final m = item as Map<String, dynamic>;
      final title = (m['title'] ?? '').toString();
      if (title.isEmpty) continue;
      final url =
          'https://es.wikipedia.org/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}';
      results.add(WebSource(
          title: title,
          url: url,
          snippet: HtmlText.strip((m['snippet'] ?? '').toString())));
      if (results.length >= limit) break;
    }
    return results;
  }
}

/// Búsqueda en internet con respaldo entre proveedores. No requiere claves de API.
///
/// Solo se envía la consulta (nunca el historial, el nombre ni las memorias).
class WebSearchService {
  static final WebSearchService instance = WebSearchService._(_dioFetcher());

  final List<SearchProvider> providers;
  final Duration timeout;

  /// Espera antes de reintentar tras un fallo de red.
  final Duration retryDelay;

  WebSearchService._(HttpTextFetcher fetch)
      : providers = [DuckDuckGoProvider(fetch), WikipediaProvider(fetch)],
        timeout = const Duration(seconds: 9),
        retryDelay = const Duration(milliseconds: 600);

  /// Para pruebas: proveedores y tiempo límite a medida.
  WebSearchService.custom(this.providers,
      {this.timeout = const Duration(seconds: 9),
      this.retryDelay = Duration.zero});

  static HttpTextFetcher _dioFetcher() {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
      responseType: ResponseType.plain,
      headers: const {
        'User-Agent':
            'KaiAssistant/3.2 (https://github.com/gustavo45a/kai-assistant)',
        'Accept-Language': 'es-ES,es;q=0.9,en;q=0.6',
      },
    ));
    return (url, {form, headers}) async {
      final response = form == null
          ? await dio.get<String>(url, options: Options(headers: headers))
          : await dio.post<String>(url,
              data: form,
              options: Options(
                  contentType: Headers.formUrlEncodedContentType,
                  headers: headers));
      final status = response.statusCode ?? 0;
      // DuckDuckGo responde 202 con una página anti-bots cuando sospecha de un robot.
      if (status != 200) throw Exception('HTTP $status');
      return response.data ?? '';
    };
  }

  Future<SearchOutcome> search(String query, {int limit = 4}) async {
    final q = query.trim();
    if (q.isEmpty) return const SearchOutcome(error: 'La consulta está vacía.');

    String? lastError;
    for (final provider in providers) {
      // Un fallo de red momentáneo es común en el celular: se reintenta una vez.
      // Un tiempo agotado no se reintenta para no hacer esperar de más al usuario.
      for (var attempt = 0; attempt < 2; attempt++) {
        try {
          final results =
              await provider.search(q, limit: limit).timeout(timeout);
          if (results.isNotEmpty)
            return SearchOutcome(sources: results, provider: provider.name);
          lastError = '${provider.name} no encontró resultados.';
          break;
        } catch (e) {
          debugPrint(
              'Búsqueda con ${provider.name} falló (intento ${attempt + 1}): $e');
          lastError = _friendlyError(e);
          if (e is TimeoutException || attempt == 1) break;
          await Future<void>.delayed(retryDelay);
        }
      }
    }
    return SearchOutcome(error: lastError ?? 'No se pudo buscar.');
  }

  static String _friendlyError(Object e) {
    if (e is DioException) {
      if (e.type == DioExceptionType.connectionError)
        return 'Sin conexión a internet.';
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        return 'El buscador tardó demasiado.';
      }
    }
    if (e is TimeoutException) return 'El buscador tardó demasiado.';
    return 'No se pudo consultar el buscador.';
  }

  /// Convierte las fuentes en texto numerado para el prompt, respetando [maxChars].
  static String buildContext(List<WebSource> sources, {int maxChars = 1400}) {
    final b = StringBuffer();
    // Los pasajes de Wikipedia (paquete local) son más largos que los fragmentos de un buscador.
    final hasWiki = sources.any(
        (s) => s.domain.endsWith('wikipedia.org') && s.snippet.length > 260);
    if (hasWiki && maxChars < 2400) maxChars = 2400;
    for (var i = 0; i < sources.length; i++) {
      final s = sources[i];
      final limit = s.domain.endsWith('wikipedia.org') ? 700 : 260;
      final snippet = s.snippet.length > limit
          ? '${s.snippet.substring(0, limit).trim()}…'
          : s.snippet;
      final entry =
          '[${i + 1}] ${s.title} (${s.domain})\n${snippet.isEmpty ? "(sin descripción)" : snippet}\n';
      if (b.length + entry.length > maxChars) break;
      b.write(entry);
    }
    return b.toString().trim();
  }
}
