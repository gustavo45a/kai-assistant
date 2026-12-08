import 'package:flutter/material.dart';
import 'agent_role.dart';
import 'prompt_template.dart';

class LocalModel {
  final String id;
  final String name;
  final String size;
  final double requiredRamGb;
  final String urlGguf;
  final String badge;
  final Color badgeColor;
  final String description;

  /// Formato de prompt que entiende el modelo.
  final PromptTemplate template;

  /// Especialidades para las que el orquestador puede elegir este modelo.
  final Set<AgentRole> roles;
  bool isDownloaded;

  LocalModel({
    required this.id,
    required this.name,
    required this.size,
    required this.requiredRamGb,
    required this.urlGguf,
    required this.badge,
    required this.badgeColor,
    required this.description,
    this.template = PromptTemplate.chatml,
    this.roles = const {AgentRole.general},
    this.isDownloaded = false,
  });
}
