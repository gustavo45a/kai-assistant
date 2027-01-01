import 'package:flutter/material.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Especialidad con la que Vantablack Hub atiende un mensaje. Cada rol se asigna al
/// mejor modelo local instalado (ver `ModelCatalog.chains`).
enum AgentRole { general, code, reasoning, quick }

extension AgentRoleInfo on AgentRole {
  String get label {
    switch (this) {
      case AgentRole.general:
        return 'General';
      case AgentRole.code:
        return 'Código';
      case AgentRole.reasoning:
        return 'Razonamiento';
      case AgentRole.quick:
        return 'Rápido';
    }
  }

  IconData get icon {
    switch (this) {
      case AgentRole.general:
        return HubIcons.auto_awesome_rounded;
      case AgentRole.code:
        return HubIcons.code_rounded;
      case AgentRole.reasoning:
        return HubIcons.psychology_alt_rounded;
      case AgentRole.quick:
        return HubIcons.bolt_rounded;
    }
  }

  String get description {
    switch (this) {
      case AgentRole.general:
        return 'Conversación, explicaciones y redacción.';
      case AgentRole.code:
        return 'Programar, depurar y explicar código.';
      case AgentRole.reasoning:
        return 'Matemáticas, lógica y problemas paso a paso.';
      case AgentRole.quick:
        return 'Saludos y preguntas cortas, al instante.';
    }
  }

  /// Máximo de tokens que puede generar en una respuesta.
  int get maxTokens {
    switch (this) {
      case AgentRole.general:
        return 512;
      case AgentRole.code:
        return 768;
      case AgentRole.reasoning:
        return 1024;
      case AgentRole.quick:
        return 256;
    }
  }

  double get temperature {
    switch (this) {
      case AgentRole.general:
        return 0.35;
      case AgentRole.code:
        return 0.2;
      case AgentRole.reasoning:
        return 0.4;
      case AgentRole.quick:
        return 0.5;
    }
  }

  double get topP => this == AgentRole.code ? 0.85 : 0.9;

  double get repeatPenalty => this == AgentRole.code ? 1.05 : 1.15;

  /// Instrucciones que se añaden al prompt de sistema según el rol.
  String get instructions {
    switch (this) {
      case AgentRole.general:
        return '';
      case AgentRole.code:
        return 'ESPECIALIDAD ACTIVA: PROGRAMACIÓN. Responde con código correcto y completo en bloques '
            'Markdown con su lenguaje. Explica solo lo necesario, en pocas líneas.';
      case AgentRole.reasoning:
        return 'ESPECIALIDAD ACTIVA: RAZONAMIENTO. Resuelve paso a paso, comprueba el resultado y '
            'termina con la respuesta final clara.';
      case AgentRole.quick:
        return 'ESPECIALIDAD ACTIVA: RESPUESTA RÁPIDA. Responde en una o dos frases.';
    }
  }

  static AgentRole? fromName(String? name) {
    for (final r in AgentRole.values) {
      if (r.name == name) return r;
    }
    return null;
  }
}
