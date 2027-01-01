import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/services/orchestrator/model_catalog.dart';
import 'package:vantablack_hub/services/orchestrator/model_selector.dart';

void main() {
  final catalog = ModelCatalog.build();

  ModelChoice choose(
    AgentRole role,
    Set<String> installed, {
    String? loaded,
    double ram = 8,
    double confidence = 1.0,
    String? preferred,
  }) =>
      ModelSelector.choose(
        role: role,
        catalog: catalog,
        installed: installed,
        totalRamGb: ram,
        loadedId: loaded,
        confidence: confidence,
        preferredGeneralId: preferred,
      );

  test(
      'código: usa el especialista si está instalado, aunque haya otro modelo cargado',
      () {
    final c = choose(AgentRole.code, {ModelCatalog.llama, ModelCatalog.coder},
        loaded: ModelCatalog.llama);
    expect(c.model!.id, ModelCatalog.coder);
    expect(c.isFallback, isFalse);
    expect(c.missingSpecialist, isNull);
  });

  test(
      'código: sin especialista responde con el modelo general cargado y sugiere instalarlo',
      () {
    final c = choose(AgentRole.code, {ModelCatalog.llama},
        loaded: ModelCatalog.llama);
    expect(c.model!.id, ModelCatalog.llama);
    expect(c.isFallback, isTrue);
    expect(c.missingSpecialist!.id, ModelCatalog.coder);
  });

  test('código en equipo de poca RAM: usa la versión ligera del especialista',
      () {
    final c = choose(
        AgentRole.code, {ModelCatalog.coder, ModelCatalog.coderSmall},
        ram: 3.0);
    expect(c.model!.id, ModelCatalog.coderSmall);
  });

  test('razonamiento: DeepSeek solo en equipos con RAM suficiente', () {
    final installed = {ModelCatalog.reasoner, ModelCatalog.llama};
    expect(choose(AgentRole.reasoning, installed, ram: 8).model!.id,
        ModelCatalog.reasoner);
    final weak = choose(AgentRole.reasoning, installed, ram: 4.0);
    expect(weak.model!.id, ModelCatalog.llama);
    expect(weak.isFallback, isTrue);
    expect(weak.missingSpecialist, isNull,
        reason: 'no se sugiere un modelo que no cabe');
  });

  test(
      'conversación: conserva el modelo general ya cargado (no recarga sin necesidad)',
      () {
    final c = choose(
        AgentRole.general, {ModelCatalog.llama, ModelCatalog.qwenChat},
        loaded: ModelCatalog.qwenChat);
    expect(c.model!.id, ModelCatalog.qwenChat);
  });

  test('conversación tras usar un especialista: vuelve a un modelo general',
      () {
    final c = choose(
        AgentRole.general, {ModelCatalog.llama, ModelCatalog.coder},
        loaded: ModelCatalog.coder);
    expect(c.model!.id, ModelCatalog.llama);
  });

  test('"rápido" no cambia de modelo: usa el general que ya está cargado', () {
    final c = choose(
        AgentRole.quick, {ModelCatalog.llama, ModelCatalog.qwenSmall},
        loaded: ModelCatalog.llama);
    expect(c.model!.id, ModelCatalog.llama);
  });

  test('con poca seguridad en la clasificación no se cambia al especialista',
      () {
    final c = choose(AgentRole.code, {ModelCatalog.llama, ModelCatalog.coder},
        loaded: ModelCatalog.llama, confidence: 0.55);
    expect(c.model!.id, ModelCatalog.llama);
  });

  test('en el arranque respeta el modelo general que el usuario eligió', () {
    final c = choose(
        AgentRole.general, {ModelCatalog.llama, ModelCatalog.qwenChat},
        preferred: ModelCatalog.qwenChat);
    expect(c.model!.id, ModelCatalog.qwenChat);
  });

  test('sin ningún modelo instalado no hay elección', () {
    expect(choose(AgentRole.general, {}).model, isNull);
  });

  test('toda cadena de preferencia usa ids que existen en el catálogo', () {
    final ids = catalog.map((m) => m.id).toSet();
    for (final chain in ModelCatalog.chains.values) {
      expect(ids.containsAll(chain), isTrue);
    }
    expect(ids.length, catalog.length, reason: 'ids únicos');
  });
}
