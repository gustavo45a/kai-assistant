import '../../models/agent_role.dart';
import '../../models/local_model.dart';
import 'model_catalog.dart';

/// Resultado de elegir qué modelo atiende un mensaje.
class ModelChoice {
  /// Modelo elegido; `null` si no hay ninguno instalado.
  final LocalModel? model;

  /// Se usa un modelo general porque falta el especialista del rol.
  final bool isFallback;

  /// Especialista recomendado que cabe en el equipo pero no está instalado.
  final LocalModel? missingSpecialist;

  const ModelChoice(
      {this.model, this.isFallback = false, this.missingSpecialist});
}

/// Reglas puras para elegir el modelo de cada rol.
///
/// El motor nativo mantiene un solo modelo en RAM y cambiarlo tarda varios
/// segundos, así que solo se cambia cuando el especialista aporta de verdad
/// (código y razonamiento) y la clasificación es fiable.
class ModelSelector {
  static const double minConfidenceToSwitch = 0.6;

  /// [installed]: ids descargados. [loadedId]: modelo en memoria ahora.
  /// [preferredGeneralId]: modelo que el usuario eligió para el chat.
  static ModelChoice choose({
    required AgentRole role,
    required List<LocalModel> catalog,
    required Set<String> installed,
    required double totalRamGb,
    String? loadedId,
    String? preferredGeneralId,
    double confidence = 1.0,
  }) {
    bool fits(LocalModel m) => m.requiredRamGb <= totalRamGb * 0.7;
    bool usable(LocalModel? m) =>
        m != null && installed.contains(m.id) && fits(m);

    final loaded = ModelCatalog.byId(catalog, loadedId);
    final chain = _chainFor(role, preferredGeneralId);

    LocalModel? best;
    for (final id in chain) {
      final m = ModelCatalog.byId(catalog, id);
      if (usable(m)) {
        best = m;
        break;
      }
    }

    // Conversación: si ya hay un modelo general cargado se conserva (sin recargar).
    final isSpecialist = role == AgentRole.code || role == AgentRole.reasoning;
    final wantsSpecialist = isSpecialist && confidence >= minConfidenceToSwitch;
    if (!wantsSpecialist) {
      if (usable(loaded) && loaded!.roles.contains(AgentRole.general)) {
        return ModelChoice(model: loaded);
      }
      return ModelChoice(model: best, isFallback: false);
    }

    // Especialista: el primero de la cadena que realmente tenga ese rol.
    if (best != null && best.roles.contains(role)) {
      return ModelChoice(model: best);
    }

    // Falta el especialista: se responde con el modelo general disponible y se sugiere instalarlo.
    final ideal = ModelCatalog.byId(catalog, ModelCatalog.chains[role]!.first);
    final missing =
        (ideal != null && !installed.contains(ideal.id) && fits(ideal))
            ? ideal
            : null;
    final fallback =
        (usable(loaded) && loaded!.roles.contains(AgentRole.general))
            ? loaded
            : best;
    return ModelChoice(
        model: fallback,
        isFallback: fallback != null,
        missingSpecialist: missing);
  }

  static List<String> _chainFor(AgentRole role, String? preferredGeneralId) {
    final chain = [...ModelCatalog.chains[role]!];
    if ((role == AgentRole.general || role == AgentRole.quick) &&
        preferredGeneralId != null &&
        chain.contains(preferredGeneralId)) {
      chain.remove(preferredGeneralId);
      chain.insert(0, preferredGeneralId);
    }
    return chain;
  }
}
