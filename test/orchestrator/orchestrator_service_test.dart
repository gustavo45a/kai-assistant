import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/models/local_model.dart';
import 'package:vantablack_hub/services/orchestrator/model_catalog.dart';
import 'package:vantablack_hub/services/orchestrator/orchestrator_service.dart';
import 'package:vantablack_hub/services/orchestrator/orchestrator_settings.dart';
import 'package:vantablack_hub/services/orchestrator/web_search_service.dart';

class FakeBackend implements OrchestratorBackend {
  String? loaded;
  final List<String> loads = [];
  AgentRole? lastRole;
  String? lastWebContext;
  String? lastToday;
  List<String> reply;
  final List<String> prompts = [];
  List<List<String>>? replies;
  Object? failWith;

  FakeBackend(
      {this.loaded, this.reply = const ['Hola, ', 'soy Vantablack Hub.']});

  @override
  String? get loadedModelId => loaded;

  @override
  Future<void> loadModel(LocalModel model, String path,
      {int threads = 4}) async {
    loads.add(model.id);
    loaded = model.id;
  }

  @override
  Stream<String> generate(
    String prompt,
    Map<String, dynamic> variables, {
    List<Map<String, String>>? history,
    AgentRole role = AgentRole.general,
    String? webContext,
    String? todayLabel,
  }) async* {
    prompts.add(prompt);
    lastRole = role;
    lastWebContext = webContext;
    lastToday = todayLabel;
    if (failWith != null) throw failWith!;
    final r = replies != null && prompts.length <= replies!.length
        ? replies![prompts.length - 1]
        : reply;
    for (final c in r) {
      yield c;
    }
  }

  @override
  Future<void> stop() async {}
}

class FakeProvider implements SearchProvider {
  final List<WebSource> results;
  final bool fail;
  int calls = 0;
  String? lastQuery;

  FakeProvider({this.results = const [], this.fail = false});

  @override
  String get name => 'Fake';

  @override
  Future<List<WebSource>> search(String query, {int limit = 4}) async {
    calls++;
    lastQuery = query;
    if (fail) throw Exception('sin red');
    return results;
  }
}

const _wiki = WebSource(
    title: 'Ulán Bator',
    url: 'https://es.wikipedia.org/wiki/Ul%C3%A1n_Bator',
    snippet: 'Es la capital de Mongolia.');

OrchestratorRequest request(
  String prompt, {
  Set<String> installed = const {ModelCatalog.llama},
  WebSearchMode web = WebSearchMode.auto,
  bool routing = true,
  AgentRole? forced,
  bool verify = false,
  bool debate = false,
  bool wiki = false,
}) {
  return OrchestratorRequest(
    prompt: prompt,
    history: const [],
    variables: const {'username': 'Alex'},
    catalog: ModelCatalog.build(),
    installedPaths: {for (final id in installed) id: '/models/$id.gguf'},
    webMode: web,
    routingEnabled: routing,
    forcedRole: forced,
    totalRamGb: 8,
    verify: verify,
    debate: debate,
    wikiEnabled: wiki,
  );
}

Future<List<OrchestratorEvent>> collect(
        Orchestrator o, OrchestratorRequest r) =>
    o.run(r).toList();

void main() {
  const wikiSource = WebSource(
      title: 'Wikipedia: Mongolia',
      url: 'https://es.wikipedia.org/wiki/Mongolia',
      snippet: 'Mongolia es un país de Asia. Su capital es Ulán Bator.');

  test(
      'Wikipedia sin conexión: en una pregunta de datos las fuentes del paquete llegan al modelo',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final asked = <String>[];
    final o = Orchestrator(
      backend: backend,
      search: WebSearchService.custom([FakeProvider()]),
      wikiLookup: (q) async {
        asked.add(q);
        return [wikiSource];
      },
    );
    final events = await collect(
        o,
        request('¿Cuál es la capital de Mongolia?',
            web: WebSearchMode.off, wiki: true));
    expect(asked, ['¿Cuál es la capital de Mongolia?']);
    expect(backend.lastWebContext, contains('Ulán Bator'));
    expect(backend.lastWebContext, contains('es.wikipedia.org'));
    final src = events.whereType<SourcesEvent>().single;
    expect(src.provider, 'Wikipedia sin conexión');
    expect(events.whereType<DoneEvent>().single.sources.single.title,
        'Wikipedia: Mongolia');
  });

  test('Wikipedia sin conexión: desactivada, saludos y código no la consultan',
      () async {
    final asked = <String>[];
    Future<List<WebSource>> lookup(String q) async {
      asked.add(q);
      return [wikiSource];
    }

    for (final c in [
      ('¿Cuál es la capital de Mongolia?', false), // desactivada
      ('hola', true), // saludo
      ('Escribe una función en Python que sume dos números', true), // código
    ]) {
      final o = Orchestrator(
          backend: FakeBackend(loaded: ModelCatalog.llama),
          search: WebSearchService.custom([FakeProvider()]),
          wikiLookup: lookup);
      await collect(
          o,
          request(c.$1,
              web: WebSearchMode.off,
              wiki: c.$2,
              installed: {ModelCatalog.coder, ModelCatalog.llama}));
    }
    expect(asked, isEmpty);
  });

  test('Wikipedia sin conexión: si el paquete falla o tarda, igual responde',
      () async {
    final o = Orchestrator(
      backend: FakeBackend(loaded: ModelCatalog.llama),
      search: WebSearchService.custom([FakeProvider()]),
      wikiLookup: (q) async => throw Exception('paquete dañado'),
    );
    final events = await collect(
        o,
        request('¿Quién fue Simón Bolívar?',
            web: WebSearchMode.off, wiki: true));
    expect(events.whereType<DoneEvent>().single.text, isNotEmpty);
    expect(events.whereType<SourcesEvent>(), isEmpty);
  });

  test('debate (código): el crítico objeta y la síntesis es la respuesta final',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.coder)
      ..replies = [
        ['def suma(a, b): return a - b  # borrador con error'],
        ['Objeción: la función resta en lugar de sumar.'],
        ['def suma(a, b):\n    return a + b'],
      ];
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o,
        request('Escribe una función en Python que sume dos números',
            web: WebSearchMode.off,
            debate: true,
            installed: {ModelCatalog.coder, ModelCatalog.llama}));
    expect(backend.prompts.length, 3);
    expect(backend.prompts[1], contains('crítico'));
    expect(backend.prompts[2], contains('resta en lugar de sumar'));
    expect(
        events
            .whereType<StatusEvent>()
            .where((e) => e.text.startsWith('Debate'))
            .length,
        2);
    expect(events.whereType<DoneEvent>().single.text, contains('a + b'));
  });

  test('debate: si el crítico dice SIN FALLOS se conserva el borrador',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.coder)
      ..replies = [
        ['def suma(a, b):\n    return a + b'],
        ['SIN FALLOS.'],
      ];
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o,
        request('Escribe una función en Python que sume dos números',
            web: WebSearchMode.off,
            debate: true,
            installed: {ModelCatalog.coder, ModelCatalog.llama}));
    expect(backend.prompts.length, 2);
    expect(events.whereType<DoneEvent>().single.text, contains('a + b'));
  });

  test('debate no aplica a conversación general', () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    await collect(
        o,
        request('Cuéntame algo interesante de los gatos',
            web: WebSearchMode.off, debate: true));
    expect(backend.prompts.length, 1);
  });

  test(
      'autoverificación: el borrador no se muestra y la respuesta final es la revisada',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama)
      ..replies = [
        ['La capital de Mongolia es Karakórum, fundada hace siglos.'],
        ['La capital de Mongolia es Ulán Bator.'],
      ];
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o,
        request('Háblame de Mongolia en general',
            web: WebSearchMode.off, verify: true));

    expect(backend.prompts.length, 2);
    expect(backend.prompts[1], contains('Karakórum'));
    expect(backend.prompts[1], contains('Háblame de Mongolia'));
    // Durante el borrador no se filtra texto al usuario.
    final firstTexts =
        events.whereType<TextEvent>().takeWhile((t) => t.isThinking);
    expect(firstTexts.every((t) => t.text.isEmpty), isTrue);
    expect(
        events
            .whereType<StatusEvent>()
            .any((e) => e.text.contains('Verificando')),
        isTrue);
    expect(events.whereType<DoneEvent>().single.text,
        'La capital de Mongolia es Ulán Bator.');
  });

  test('autoverificación: si la revisión sale vacía se conserva el borrador',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama)
      ..replies = [
        ['Una respuesta completa y razonable sobre el tema.'],
        [''],
      ];
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o,
        request('Explícame la fotosíntesis',
            web: WebSearchMode.off, verify: true));
    expect(events.whereType<DoneEvent>().single.text,
        'Una respuesta completa y razonable sobre el tema.');
  });

  test('autoverificación: respuestas rápidas (saludos) no se revisan',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    await collect(o, request('hola', web: WebSearchMode.off, verify: true));
    expect(backend.prompts.length, 1);
  });

  test('sin autoverificación hay una sola generación', () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    await collect(
        o, request('Explícame la fotosíntesis', web: WebSearchMode.off));
    expect(backend.prompts.length, 1);
  });

  test('código: carga el especialista y responde con el rol de código',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o,
        request('Escribe una función en Dart que ordene una lista',
            installed: {ModelCatalog.llama, ModelCatalog.coder}));

    final plan = events.whereType<PlanEvent>().single;
    expect(plan.model.id, ModelCatalog.coder);
    expect(plan.willSwitchModel, isTrue);
    expect(backend.loads, [ModelCatalog.coder]);
    expect(backend.lastRole, AgentRole.code);
    expect(events.whereType<StatusEvent>().map((e) => e.text),
        contains('Cargando Qwen 2.5 Coder 1.5B…'));

    final done = events.whereType<DoneEvent>().single;
    expect(done.text, 'Hola, soy Vantablack Hub.');
    expect(done.role, AgentRole.code);
    expect(done.missingSpecialist, isNull);
  });

  test('si el modelo correcto ya está cargado no se recarga', () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    await collect(o, request('Cuéntame sobre la historia de Roma'));
    expect(backend.loads, isEmpty);
  });

  test('sin el especialista responde con el general y recomienda instalarlo',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events =
        await collect(o, request('Arréglame este bug de python en main.py'));
    final done = events.whereType<DoneEvent>().single;
    expect(done.model.id, ModelCatalog.llama);
    expect(done.missingSpecialist!.id, ModelCatalog.coder);
  });

  test('búsqueda explícita: pasa las fuentes numeradas y la fecha al modelo',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final provider = FakeProvider(results: [_wiki]);
    final o = Orchestrator(
        backend: backend,
        search: WebSearchService.custom([provider]),
        now: () => DateTime(2026, 12, 8));
    final events = await collect(
        o, request('Busca en internet cuál es la capital de Mongolia'));

    expect(provider.lastQuery, 'cuál es la capital de Mongolia');
    expect(events.whereType<SourcesEvent>().single.sources.single.title,
        'Ulán Bator');
    expect(backend.lastWebContext,
        startsWith('[1] Ulán Bator (es.wikipedia.org)'));
    expect(backend.lastToday, '8 de diciembre de 2026');
    expect(events.whereType<DoneEvent>().single.sources.length, 1);
  });

  test('quita del inicio la línea de fuente que repiten los modelos pequeños',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama, reply: [
      '[1] Ulán Bator (es.wikipedia.org)\n\n',
      'La capital de Mongolia es Ulán Bator.',
    ]);
    final o = Orchestrator(
        backend: backend,
        search: WebSearchService.custom([
          FakeProvider(results: [_wiki])
        ]));
    final events = await collect(
        o, request('Busca en internet cuál es la capital de Mongolia'));
    expect(events.whereType<DoneEvent>().single.text,
        'La capital de Mongolia es Ulán Bator.');
    expect(
        events
            .whereType<TextEvent>()
            .every((e) => !e.text.contains('(es.wikipedia.org)')),
        isTrue,
        reason: 'ni siquiera durante el streaming');
  });

  test('la búsqueda solo envía la consulta, no el historial ni el nombre',
      () async {
    final provider = FakeProvider(results: [_wiki]);
    final o = Orchestrator(
        backend: FakeBackend(loaded: ModelCatalog.llama),
        search: WebSearchService.custom([provider]));
    final r = OrchestratorRequest(
      prompt: 'Busca en internet noticias de tecnología',
      history: const [
        {'sender': 'user', 'text': 'Mi contraseña del banco es 1234'}
      ],
      variables: const {
        'username': 'Evelyn Secreta',
        'memoriaAprendida': ['vive en la calle Falsa 123']
      },
      catalog: ModelCatalog.build(),
      installedPaths: {ModelCatalog.llama: '/m/llama.gguf'},
    );
    await collect(o, r);
    expect(provider.lastQuery, 'noticias de tecnología');
    expect(provider.lastQuery, isNot(contains('Evelyn')));
    expect(provider.lastQuery, isNot(contains('1234')));
  });

  test('modo apagado no busca aunque lo pidas', () async {
    final provider = FakeProvider(results: [_wiki]);
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([provider]));
    final events = await collect(
        o,
        request('Busca en internet la capital de Mongolia',
            web: WebSearchMode.off));
    expect(provider.calls, 0);
    expect(backend.lastWebContext, isNull);
    expect(events.whereType<DoneEvent>().single.sources, isEmpty);
  });

  test('modo automático no busca preguntas de conocimiento estable', () async {
    final provider = FakeProvider(results: [_wiki]);
    final o = Orchestrator(
        backend: FakeBackend(loaded: ModelCatalog.llama),
        search: WebSearchService.custom([provider]));
    await collect(o, request('Explícame qué es la fotosíntesis'));
    expect(provider.calls, 0);
  });

  test('modo siempre busca en cada mensaje', () async {
    final provider = FakeProvider(results: [_wiki]);
    final o = Orchestrator(
        backend: FakeBackend(loaded: ModelCatalog.llama),
        search: WebSearchService.custom([provider]));
    await collect(o,
        request('Explícame qué es la fotosíntesis', web: WebSearchMode.always));
    expect(provider.calls, 1);
  });

  test('si la búsqueda falla igual responde y lo informa', () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend,
        search: WebSearchService.custom([FakeProvider(fail: true)]));
    final events = await collect(
        o, request('¿Cuáles son las últimas noticias de tecnología?'));
    final done = events.whereType<DoneEvent>().single;
    expect(done.text, 'Hola, soy Vantablack Hub.');
    expect(done.searchError, isNotEmpty);
    expect(done.sources, isEmpty);
    expect(backend.lastWebContext, isNull);
  });

  test(
      'razonamiento con DeepSeek: oculta el pensamiento y avisa que está pensando',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.reasoner, reply: [
      'Sumo 345 por 12…',
      ' son 4140.</think>',
      '\n\nEl resultado es 4140.'
    ]);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o,
        request('Calcula 345 * 12 paso a paso',
            installed: {ModelCatalog.reasoner, ModelCatalog.llama}));

    final texts = events.whereType<TextEvent>().toList();
    expect(texts.first.isThinking, isTrue);
    expect(texts.first.text, isEmpty);
    expect(texts.last.isThinking, isFalse);
    expect(events.whereType<DoneEvent>().single.text, 'El resultado es 4140.');
    expect(backend.lastRole, AgentRole.reasoning);
  });

  test('si DeepSeek se queda sin tokens pensando, se muestra lo que razonó',
      () async {
    final backend = FakeBackend(
        loaded: ModelCatalog.reasoner, reply: ['Voy pensando mucho…']);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    final events = await collect(
        o, request('Calcula 12 * 12', installed: {ModelCatalog.reasoner}));
    expect(events.whereType<DoneEvent>().single.text,
        contains('No alcancé a terminar de razonar'));
  });

  test('el rol elegido a mano manda aunque el orquestador esté apagado',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    await collect(
        o,
        request('hola',
            installed: {ModelCatalog.llama, ModelCatalog.coder},
            routing: false,
            forced: AgentRole.code));
    expect(backend.loads, [ModelCatalog.coder]);
  });

  test('con el orquestador apagado todo va al modelo general', () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama);
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    await collect(
        o,
        request('Escribe una función en Dart',
            installed: {ModelCatalog.llama, ModelCatalog.coder},
            routing: false));
    expect(backend.loads, isEmpty);
    expect(backend.lastRole, AgentRole.general);
  });

  test('sin ningún modelo descargado lanza NoModelInstalledException',
      () async {
    final o = Orchestrator(
        backend: FakeBackend(),
        search: WebSearchService.custom([FakeProvider()]));
    expect(() => collect(o, request('hola', installed: {})),
        throwsA(isA<NoModelInstalledException>()));
  });

  test(
      'si el motor falla, el error llega a quien llamó (para mostrarlo con Reintentar)',
      () async {
    final backend = FakeBackend(loaded: ModelCatalog.llama)
      ..failWith = Exception('Failed to decode prompt');
    final o = Orchestrator(
        backend: backend, search: WebSearchService.custom([FakeProvider()]));
    expect(() => collect(o, request('Cuéntame algo')), throwsException);
  });

  test('spanishDate formatea la fecha en español', () {
    expect(
        Orchestrator.spanishDate(DateTime(2027, 3, 1)), '1 de marzo de 2027');
  });
}
