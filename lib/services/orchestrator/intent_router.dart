import '../../models/agent_role.dart';

/// Cuánta necesidad de internet detectó el router en un mensaje.
enum SearchIntent { none, possible, explicit }

/// Decisión del router para un mensaje.
class RoutePlan {
  final AgentRole role;

  /// Seguridad de la clasificación (0–1). Con poca seguridad no se cambia de modelo.
  final double confidence;
  final SearchIntent search;
  final double searchScore;

  /// Texto que se enviará al buscador (solo la consulta, nunca el historial).
  final String searchQuery;

  /// Motivo breve para mostrar al usuario.
  final String reason;

  const RoutePlan({
    required this.role,
    required this.confidence,
    required this.search,
    required this.searchScore,
    required this.searchQuery,
    required this.reason,
  });

  @override
  String toString() =>
      'RoutePlan($role, conf=${confidence.toStringAsFixed(2)}, search=$search/${searchScore.toStringAsFixed(2)})';
}

class _Signal {
  final RegExp pattern;
  final double weight;
  const _Signal(this.pattern, this.weight);
}

/// Router de reglas del orquestador: decide la especialidad y si hace falta
/// internet en pocos milisegundos y sin gastar RAM (no usa un modelo extra).
class IntentRouter {
  /// Puntuación mínima para tratar un mensaje como de una especialidad.
  static const double roleThreshold = 0.5;

  /// Puntuación mínima de búsqueda para activarla sola en modo automático.
  static const double autoSearchThreshold = 0.65;

  /// Minúsculas y sin acentos, **conservando la longitud** para poder recortar el texto original.
  static String normalize(String text) {
    const from = 'áéíóúüñàèìòùâêîôû';
    const to = 'aeiouunaeiouaeiou';
    final b = StringBuffer();
    for (final unit in text.toLowerCase().runes) {
      final ch = String.fromCharCode(unit);
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }

  static RegExp _r(String p) => RegExp(p, caseSensitive: false);

  // --- Código ---
  static final List<_Signal> _codeSignals = [
    _Signal(_r(r'```'), 0.9),
    _Signal(
        _r(r'\b(def|function|void|println|console\.log|system\.out|npm install|pip install|pubspec|build\.gradle|import \w+|#include)\b'),
        0.55),
    _Signal(_r(r'=>|\(\)\s*\{|;\s*$|\{\s*$|</?[a-z][a-z0-9]*>'), 0.45),
    _Signal(
        _r(r'\w\.(dart|py|js|ts|kt|java|cpp|rs|go|php|html|css|json|yaml|yml|sh|sql|gradle)\b'),
        0.5),
    _Signal(
        _r(r'\b(dart|flutter|python|java|javascript|typescript|kotlin|swift|rust|golang|c\+\+|c#|php|ruby|bash|powershell|react|node|django|laravel|android|ios|html|css|json|yaml|docker|git|github|linux)\b'),
        0.4),
    _Signal(
        _r(r'\b(sql|mysql|postgres|postgresql|sqlite|mongodb|base de datos|select \w+ from)\b'),
        0.55),
    _Signal(
        _r(r'\w*exception\b|nullpointer|segfault|stack ?overflow|\bnpe\b|\berror \d{3}\b'),
        0.55),
    _Signal(
        _r(r'\b(rebase|merge|checkout|branch|pull request|clone|stash|cherry-pick|commit|push|pull)\b'),
        0.35),
    _Signal(
        _r(r'\b(funcion|clase|metodo|variable|bucle|array|arreglo|bug|compilar|compilador|depurar|debug|refactoriza\w*|regex|script|endpoint|api|query|excepcion|exception|stacktrace|stack trace|traceback|null|undefined|codigo|algoritmo|repositorio|commit|framework|libreria|widget|backend|frontend)\b'),
        0.35),
    _Signal(
        _r(r'\b(escribe|crea|genera|haz|hazme|implementa|programa|desarrolla)\w*\s+(un|una|el|la|unos|unas)?\s*(codigo|script|programa|funcion|app|aplicacion|clase|widget|componente|bot|api|pagina)'),
        0.55),
    _Signal(
        _r(r'\b(error|fallo|falla|crash|no compila|no funciona)\b.*\b(linea|codigo|build|compil|app)\b'),
        0.4),
  ];

  // --- Razonamiento ---
  static final List<_Signal> _reasoningSignals = [
    _Signal(_r(r'\d\s*[+*/×÷^]\s*\d'), 0.55),
    _Signal(_r(r'\d\s+-\s+\d'), 0.3),
    _Signal(_r(r'\d+\s*[a-z]\s*[+\-=]\s*\d'), 0.5),
    _Signal(
        _r(r'\b(ecuacion|ecuaciones|integral|derivada|probabilidad|teorema|logaritmo|matriz|silogismo|acertijo|sucesion|estadistica)\b'),
        0.5),
    _Signal(
        _r(r'\b(calcula|calcular|resuelve|resuelva|resolver|demuestra|demostrar|demostracion|factoriza\w*|simplifica\w*|porcentaje|limite de)\b'),
        0.4),
    _Signal(
        _r(r'\b(raiz cuadrada|raiz cubica|potencia|fraccion|promedio|media aritmetica)\b'),
        0.3),
    // Problemas de palabras: cantidades con unidades + preguntas de cálculo ("a qué distancia están…").
    _Signal(
        _r(r'\d+\s*(km/h|km|kg|g|m|cm|horas?|h|minutos?|min|segundos?|litros?|metros?|pesos|euros|dolares|%|grados)\b'),
        0.3),
    _Signal(
        _r(r'\b(distancia|velocidad|rapidez|despues de|en total|cuanto tiempo|cuantas veces|recorre\w*)\b'),
        0.3),
    _Signal(
        _r(r'\b(paso a paso|razona|razonamiento|piensa bien|logica|problema de logica)\b'),
        0.4),
    _Signal(_r(r'\bcuantos?\b.*\d|\d.*\bcuantos?\b'), 0.3),
    _Signal(_r(r'\b(si|cada)\b.*\d+.*\b(cuanto|cuantos|cuantas)\b'), 0.3),
  ];

  // --- Búsqueda ---
  static final RegExp _explicitSearch = _r(
    r'\b(busca|buscar|buscame|busques|buscarlo|googlea|googlear|investiga|investigar|consulta)\b.{0,25}\b(internet|web|google|linea|online|red)\b'
    r'|\ben internet\b|\bsegun (internet|la web|google)\b|\bcon fuentes\b|\bbusca (en la web|online)\b',
  );
  static final List<_Signal> _searchSignals = [
    _Signal(_r(r'\b(noticias?|que paso|ultima hora|en vivo|titulares)\b'), 0.8),
    _Signal(
        _r(r'\b(clima|pronostico|temperatura en|va a llover|llueve)\b'), 0.8),
    _Signal(
        _r(r'\b(precio (de|del|de la)|cotizacion|tipo de cambio|cuanto (cuesta|vale|esta)|dolar|bitcoin|criptomoneda|acciones de)\b'),
        0.75),
    _Signal(
        _r(r'\b(resultado|marcador|quien gano|tabla de posiciones|clasificacion)\b.*\b(hoy|ayer|anoche|ultimo|jornada|partido)\b'),
        0.85),
    _Signal(
        _r(r'\b(ultima version|version mas reciente|ultimos? lanzamientos?|recientemente|mas reciente|estreno|cuando sale|fecha de lanzamiento|fecha de estreno)\b'),
        0.7),
    _Signal(
        _r(r'\bquien es (el|la) (actual )?(presidente|ceo|director|gobernador|alcalde|campeon|primer ministro)\b'),
        0.7),
    _Signal(_r(r'\b(2025|2026|2027)\b'), 0.5),
    _Signal(
        _r(r'\b(hoy|actualmente|ahora mismo|en este momento|esta semana|este mes|este ano)\b'),
        0.35),
  ];

  static final RegExp _greeting = _r(
    r'^(hola|holi|buenas|buenos dias|buenas tardes|buenas noches|hey|que tal|como estas|como va|gracias|muchas gracias|ok|okay|vale|listo|adios|hasta luego|chao|perfecto|genial|entendido|de nada)\b',
  );

  static double _score(List<_Signal> signals, String text) {
    var remaining = 1.0;
    for (final s in signals) {
      if (s.pattern.hasMatch(text)) remaining *= (1 - s.weight);
    }
    return 1 - remaining;
  }

  /// Clasifica [prompt]. Si [forcedRole] no es nulo manda sobre la detección.
  static RoutePlan route(String prompt, {AgentRole? forcedRole}) {
    final text = normalize(prompt);
    final codeScore = _score(_codeSignals, text);
    final reasoningScore = _score(_reasoningSignals, text);

    final explicit = _explicitSearch.hasMatch(text);
    final searchScore = explicit ? 1.0 : _score(_searchSignals, text);
    final searchIntent = explicit
        ? SearchIntent.explicit
        : (searchScore >= autoSearchThreshold
            ? SearchIntent.possible
            : SearchIntent.none);

    AgentRole role = AgentRole.general;
    double confidence = 0.5;
    String reason = 'Conversación general';

    if (forcedRole != null) {
      role = forcedRole;
      confidence = 1.0;
      reason = 'Elegiste ${forcedRole.label}';
    } else if (codeScore >= roleThreshold && codeScore >= reasoningScore) {
      role = AgentRole.code;
      confidence = (0.5 + codeScore / 2).clamp(0.0, 1.0);
      reason = 'Detecté una tarea de programación';
    } else if (reasoningScore >= roleThreshold) {
      role = AgentRole.reasoning;
      confidence = (0.5 + reasoningScore / 2).clamp(0.0, 1.0);
      reason = 'Parece un problema que requiere razonar';
    } else if (searchIntent == SearchIntent.none &&
        text.trim().length <= 28 &&
        (_greeting.hasMatch(text.trim()) || text.trim().length <= 10)) {
      role = AgentRole.quick;
      confidence = 0.9;
      reason = 'Mensaje corto';
    }

    return RoutePlan(
      role: role,
      confidence: confidence,
      search: searchIntent,
      searchScore: searchScore,
      searchQuery: buildSearchQuery(prompt),
      reason: reason,
    );
  }

  static final RegExp _politeStart = _r(
      r'^\s*(?:(?:hola|oye|hey|kai|vantablack|hub|por favor|porfa|disculpa|una pregunta)[\s,.:;!¡-]*)+');
  static final RegExp _searchCommand = _r(
    r'\b(?:(?:puedes|podrias|me puedes|quiero que|necesito que|te pido que)\s+)?'
    r'(?:buscarlo|buscar|buscame|busques|busca|googlear|googlea|investigar|investiga|consulta)\b\s*'
    r'(?:en\s+)?(?:internet|la web|web|google|linea|online|la red)?\s*(?:sobre|acerca de|de|que)?\s*',
  );

  /// Extrae solo la consulta de búsqueda: sin saludos, sin la orden de buscar y sin signos sobrantes.
  static String buildSearchQuery(String prompt) {
    var original = prompt.trim();
    var norm = normalize(original);

    // La normalización conserva la longitud, así que los índices valen para el texto original.
    final polite = _politeStart.firstMatch(norm);
    if (polite != null && polite.end < original.length) {
      original = original.substring(polite.end);
      norm = norm.substring(polite.end);
    }
    final command = _searchCommand.firstMatch(norm);
    if (command != null &&
        command.end > command.start &&
        command.end < original.length) {
      original = (original.substring(0, command.start) +
          original.substring(command.end));
    }

    var query = original
        .replaceAll(RegExp(r'[¿?¡!]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    query = query.replaceAll(RegExp(r'^[\s,.:;-]+|[\s,.:;-]+$'), '');
    if (query.length < 3)
      query = prompt
          .replaceAll(RegExp(r'[¿?¡!]+'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    if (query.length > 150) query = query.substring(0, 150).trim();
    return query;
  }
}
