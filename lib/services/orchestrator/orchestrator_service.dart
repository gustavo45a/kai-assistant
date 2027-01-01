import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../models/agent_role.dart';
import '../../models/local_model.dart';
import '../../models/prompt_template.dart';
import '../local_llm_service.dart';
import 'hybrid_backend.dart';
import 'intent_router.dart';
import 'model_selector.dart';
import 'orchestrator_settings.dart';
import 'source_echo_filter.dart';
import 'think_filter.dart';
import '../wiki/wiki_search.dart';
import 'web_search_service.dart';

/// Acceso al motor de inferencia; se abstrae para poder probar el orquestador sin el motor nativo.
abstract class OrchestratorBackend {
  String? get loadedModelId;
  Future<void> loadModel(LocalModel model, String path, {int threads});
  Stream<String> generate(
    String prompt,
    Map<String, dynamic> variables, {
    List<Map<String, String>>? history,
    AgentRole role,
    String? webContext,
    String? todayLabel,
  });
  Future<void> stop();
}

/// Implementación real sobre [LocalLLMService].
class LocalLlmBackend implements OrchestratorBackend {
  final LocalLLMService _llm;

  LocalLlmBackend([LocalLLMService? llm])
      : _llm = llm ?? LocalLLMService.instance;

  @override
  String? get loadedModelId => _llm.isModelLoaded ? _llm.loadedModelId : null;

  @override
  Future<void> loadModel(LocalModel model, String path, {int threads = 4}) =>
      _llm.initializeRealModel(path,
          threads: threads, template: model.template, modelId: model.id);

  @override
  Stream<String> generate(
    String prompt,
    Map<String, dynamic> variables, {
    List<Map<String, String>>? history,
    AgentRole role = AgentRole.general,
    String? webContext,
    String? todayLabel,
  }) =>
      _llm.generateResponseStream(prompt, variables,
          history: history,
          role: role,
          webContext: webContext,
          todayLabel: todayLabel);

  @override
  Future<void> stop() => _llm.stop();
}

/// Todo lo que el orquestador necesita saber de un mensaje.
class OrchestratorRequest {
  final String prompt;
  final List<Map<String, String>> history;
  final Map<String, dynamic> variables;
  final List<LocalModel> catalog;

  /// Modelos descargados: id → ruta del archivo.
  final Map<String, String> installedPaths;
  final bool routingEnabled;
  final WebSearchMode webMode;

  /// Especialidad elegida a mano por el usuario (manda sobre la detección).
  final AgentRole? forcedRole;
  final String? preferredGeneralId;
  final double totalRamGb;
  final int threads;

  /// Autoverificación: el modelo escribe un borrador, lo revisa y entrega la versión más precisa.
  final bool verify;

  /// Debate en los modos de código y razonamiento: un crítico ataca el borrador y se responde con la síntesis.
  final bool debate;

  /// Wikipedia sin conexión: en preguntas de datos se consulta el paquete local (si está instalado).
  final bool wikiEnabled;

  const OrchestratorRequest({
    required this.prompt,
    required this.history,
    required this.variables,
    required this.catalog,
    required this.installedPaths,
    this.routingEnabled = true,
    this.webMode = WebSearchMode.auto,
    this.forcedRole,
    this.preferredGeneralId,
    this.totalRamGb = 4.0,
    this.threads = 4,
    this.verify = false,
    this.debate = false,
    this.wikiEnabled = false,
  });
}

/// Eventos que el orquestador va emitiendo para que la pantalla muestre los pasos.
abstract class OrchestratorEvent {
  const OrchestratorEvent();
}

/// Decisión tomada: qué especialidad, qué modelo y si buscará en internet.
class PlanEvent extends OrchestratorEvent {
  final RoutePlan plan;
  final LocalModel model;
  final bool willSwitchModel;
  final bool willSearch;

  const PlanEvent(
      {required this.plan,
      required this.model,
      required this.willSwitchModel,
      required this.willSearch});
}

/// Paso en curso en lenguaje claro ("Buscando en internet…").
class StatusEvent extends OrchestratorEvent {
  final String text;

  const StatusEvent(this.text);
}

class SourcesEvent extends OrchestratorEvent {
  final List<WebSource> sources;
  final String? provider;

  const SourcesEvent(this.sources, this.provider);
}

/// Texto visible acumulado de la respuesta (ya sin el razonamiento interno).
class TextEvent extends OrchestratorEvent {
  final String text;

  /// El modelo de razonamiento todavía está pensando.
  final bool isThinking;

  const TextEvent(this.text, {this.isThinking = false});
}

class DoneEvent extends OrchestratorEvent {
  final String text;
  final AgentRole role;
  final LocalModel model;
  final List<WebSource> sources;

  /// Por qué no se pudo buscar en internet, si se había intentado.
  final String? searchError;

  /// Especialista recomendado que no está instalado.
  final LocalModel? missingSpecialist;

  const DoneEvent({
    required this.text,
    required this.role,
    required this.model,
    this.sources = const [],
    this.searchError,
    this.missingSpecialist,
  });
}

/// No hay ningún modelo descargado que pueda atender el mensaje.
class NoModelInstalledException implements Exception {
  final AgentRole role;

  const NoModelInstalledException(this.role);

  @override
  String toString() => 'NoModelInstalledException($role)';
}

/// Orquestador de Vantablack Hub: decide la especialidad, elige y carga el modelo adecuado,
/// consulta internet si hace falta y genera la respuesta.
///
/// No usa un modelo extra para decidir: el motor nativo mantiene un solo modelo en
/// RAM, así que el "orquestador" es un router de reglas que no consume memoria y los
/// especialistas se cargan por turnos.
class Orchestrator {
  final OrchestratorBackend backend;
  final WebSearchService search;
  final DateTime Function() now;

  /// Consulta a la Wikipedia sin conexión (paquete local). Null si la app no la tiene.
  final Future<List<WebSource>> Function(String question)? wikiLookup;
  bool _cancelled = false;

  Orchestrator(
      {OrchestratorBackend? backend,
      WebSearchService? search,
      DateTime Function()? now,
      this.wikiLookup})
      : backend = backend ?? HybridBackend.standard(),
        search = search ?? WebSearchService.instance,
        now = now ?? DateTime.now;

  void cancel() {
    _cancelled = true;
    backend.stop();
  }

  static const List<String> _months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];

  @visibleForTesting
  static String spanishDate(DateTime d) =>
      '${d.day} de ${_months[d.month - 1]} de ${d.year}';

  /// Decide si este mensaje debe consultar internet.
  @visibleForTesting
  static bool shouldSearch(RoutePlan plan, WebSearchMode mode) {
    switch (mode) {
      case WebSearchMode.off:
        return false;
      case WebSearchMode.always:
        return true;
      case WebSearchMode.auto:
        return plan.search != SearchIntent.none;
    }
  }

  /// El crítico responde "SIN FALLOS" cuando no encuentra nada que objetar.
  @visibleForTesting
  static bool noFlaws(String critique) {
    final t = critique.toUpperCase().replaceAll(RegExp(r'[^A-ZÁÉÍÓÚÑ ]'), '');
    return t.contains('SIN FALLOS') || t.contains('NO HAY FALLOS');
  }

  @visibleForTesting
  static String criticPrompt(String question, String draft) =>
      'Eres un crítico exigente. Pregunta del usuario:\n$question\n\n'
      'Respuesta propuesta:\n$draft\n\n'
      'Busca errores concretos: datos o cálculos incorrectos, fallos de lógica, código que no compila o '
      'no cubre casos límite, partes que no responden a lo pedido. Enumera solo objeciones reales y '
      'verificables, breves. Si no encuentras ninguna, responde únicamente: SIN FALLOS.';

  @visibleForTesting
  static String debatePrompt(String question, String draft, String critique) =>
      'Pregunta del usuario:\n$question\n\n'
      'Respuesta propuesta:\n$draft\n\n'
      'Objeciones de un crítico:\n$critique\n\n'
      'Evalúa cada objeción: acepta las que sean correctas y corrige la respuesta; rechaza las que '
      'sean erróneas. Escribe SOLO la respuesta final, completa y precisa, en español, sin mencionar '
      'el debate, el crítico ni el borrador.';

  /// Pide al modelo revisar su borrador y entregar la versión final más precisa.
  @visibleForTesting
  static String verificationPrompt(String question, String draft) =>
      'Pregunta del usuario:\n$question\n\n'
      'Borrador de respuesta:\n$draft\n\n'
      'Revisa el borrador con cuidado: comprueba cada dato, cálculo y afirmación, corrige errores, '
      'quita lo que no esté respaldado y completa lo que falte. Si el borrador ya es correcto, '
      'conserva su contenido. Escribe SOLO la respuesta final, en español, sin mencionar el borrador ni la revisión.';

  Stream<OrchestratorEvent> run(OrchestratorRequest r) async* {
    _cancelled = false;

    // 1. Planificar
    var plan = IntentRouter.route(r.prompt, forcedRole: r.forcedRole);
    if (!r.routingEnabled && r.forcedRole == null) {
      plan = RoutePlan(
        role: AgentRole.general,
        confidence: 1.0,
        search: plan.search,
        searchScore: plan.searchScore,
        searchQuery: plan.searchQuery,
        reason: 'Orquestador desactivado',
      );
    }
    final doSearch = shouldSearch(plan, r.webMode);

    final choice = ModelSelector.choose(
      role: plan.role,
      catalog: r.catalog,
      installed: r.installedPaths.keys.toSet(),
      totalRamGb: r.totalRamGb,
      loadedId: backend.loadedModelId,
      preferredGeneralId: r.preferredGeneralId,
      confidence: plan.confidence,
    );
    final model = choice.model;
    if (model == null) throw NoModelInstalledException(plan.role);

    final needsLoad = backend.loadedModelId != model.id;
    yield PlanEvent(
        plan: plan,
        model: model,
        willSwitchModel: needsLoad && backend.loadedModelId != null,
        willSearch: doSearch);

    // 2. Buscar en internet y cargar el modelo a la vez: así la búsqueda no suma tiempo a la carga.
    Future<SearchOutcome>? searching;
    if (doSearch) {
      yield const StatusEvent('Buscando en internet…');
      searching = search.search(plan.searchQuery);
    }

    if (needsLoad) {
      yield StatusEvent('Cargando ${model.name}…');
      await backend.loadModel(model, r.installedPaths[model.id]!,
          threads: r.threads);
    }
    if (_cancelled) return;

    var sources = const <WebSource>[];
    String? searchError;
    if (searching != null) {
      final outcome = await searching;
      if (_cancelled) return;
      if (outcome.hasResults) {
        sources = outcome.sources;
        yield SourcesEvent(sources, outcome.provider);
      } else {
        searchError = outcome.error ?? 'No se encontraron resultados.';
      }
    }

    // 2b. Wikipedia sin conexión: en preguntas de datos, los pasajes del paquete local van como fuentes.
    if (r.wikiEnabled &&
        wikiLookup != null &&
        plan.role == AgentRole.general &&
        WikiSearch.looksFactual(r.prompt)) {
      yield const StatusEvent('Consultando Wikipedia sin conexión…');
      List<WebSource> wiki = const [];
      try {
        wiki = await wikiLookup!(r.prompt).timeout(const Duration(seconds: 8));
      } catch (_) {}
      if (_cancelled) return;
      if (wiki.isNotEmpty) {
        sources = [...sources, ...wiki];
        searchError = null; // con Wikipedia ya hay de dónde responder
        yield SourcesEvent(sources, 'Wikipedia sin conexión');
      }
    }

    // 3. Responder
    yield const StatusEvent('Escribiendo…');
    final webContext =
        sources.isEmpty ? null : WebSearchService.buildContext(sources);
    // La plantilla de DeepSeek abre <think> al final del prompt, así que su respuesta empieza dentro del razonamiento.
    final filter =
        ThinkFilter(startsInside: model.template == PromptTemplate.deepseek);

    final stream = backend.generate(
      r.prompt,
      r.variables,
      history: r.history,
      role: plan.role,
      webContext: webContext,
      todayLabel: webContext == null ? null : spanishDate(now()),
    );

    // Con la autoverificación el primer pase es un borrador: no se muestra, se revisa antes.
    final debating = r.debate &&
        (plan.role == AgentRole.code || plan.role == AgentRole.reasoning);
    final willVerify = (r.verify || debating) && plan.role != AgentRole.quick;
    await for (final chunk in stream) {
      if (_cancelled) break;
      filter.add(chunk);
      if (willVerify) {
        yield const TextEvent('', isThinking: true);
      } else {
        yield TextEvent(
            SourceEchoFilter.clean(filter.visible, sources, isFinal: false),
            isThinking: filter.isThinking);
      }
    }

    var text = SourceEchoFilter.clean(filter.finish(), sources);

    if (debating && !_cancelled && text.trim().length >= 20) {
      final draft = text;
      yield const StatusEvent('Debate: el crítico revisa la respuesta…');
      final criticFilter =
          ThinkFilter(startsInside: model.template == PromptTemplate.deepseek);
      await for (final chunk in backend.generate(
        criticPrompt(r.prompt, draft),
        r.variables,
        history: null,
        role: plan.role,
        webContext: webContext,
        todayLabel: webContext == null ? null : spanishDate(now()),
      )) {
        if (_cancelled) break;
        criticFilter.add(chunk);
        yield const TextEvent('', isThinking: true);
      }
      final critique = criticFilter.finish().trim();
      if (_cancelled) return;
      if (critique.isEmpty || noFlaws(critique)) {
        // El crítico no encontró fallos: el borrador se mantiene.
        yield TextEvent(draft);
      } else {
        yield const StatusEvent('Debate: respondiendo a las objeciones…');
        final finalFilter = ThinkFilter(
            startsInside: model.template == PromptTemplate.deepseek);
        await for (final chunk in backend.generate(
          debatePrompt(r.prompt, draft, critique),
          r.variables,
          history: null,
          role: plan.role,
          webContext: webContext,
          todayLabel: webContext == null ? null : spanishDate(now()),
        )) {
          if (_cancelled) break;
          finalFilter.add(chunk);
          yield TextEvent(
              SourceEchoFilter.clean(finalFilter.visible, sources,
                  isFinal: false),
              isThinking: finalFilter.isThinking);
        }
        final synthesis = SourceEchoFilter.clean(finalFilter.finish(), sources);
        text = synthesis.trim().length >= 10 ? synthesis : draft;
      }
    } else if (willVerify && !_cancelled && text.trim().length >= 20) {
      yield const StatusEvent('Verificando la respuesta…');
      final draft = text;
      final second =
          ThinkFilter(startsInside: model.template == PromptTemplate.deepseek);
      await for (final chunk in backend.generate(
        verificationPrompt(r.prompt, draft),
        r.variables,
        history: null,
        role: plan.role,
        webContext: webContext,
        todayLabel: webContext == null ? null : spanishDate(now()),
      )) {
        if (_cancelled) break;
        second.add(chunk);
        yield TextEvent(
            SourceEchoFilter.clean(second.visible, sources, isFinal: false),
            isThinking: second.isThinking);
      }
      final revised = SourceEchoFilter.clean(second.finish(), sources);
      // Si la revisión sale vacía o se cortó, vale el borrador.
      text = revised.trim().length >= 10 ? revised : draft;
    } else if (willVerify) {
      yield TextEvent(text);
    }
    if (text.trim().isEmpty && filter.thinking.isNotEmpty) {
      // Se acabaron los tokens antes de que terminara de razonar: mejor mostrar lo que llevaba que nada.
      text =
          'No alcancé a terminar de razonar. Esto es lo que llevaba:\n\n${filter.thinking}';
    }

    yield DoneEvent(
      text: text,
      role: plan.role,
      model: model,
      sources: sources,
      searchError: searchError,
      missingSpecialist: choice.missingSpecialist,
    );
  }
}
