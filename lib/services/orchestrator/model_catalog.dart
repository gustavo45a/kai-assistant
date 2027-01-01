import 'package:flutter/material.dart';
import '../../models/agent_role.dart';
import '../../models/local_model.dart';
import '../../models/prompt_template.dart';

/// Catálogo de modelos locales y cadena de preferencia de cada especialidad.
class ModelCatalog {
  static const String llama = 'llama_3_2_1b';
  static const String qwenSmall = 'qwen_0.5b_chat_q4';
  static const String qwenChat = 'qwen_1.5b_chat';
  static const String coderSmall = 'qwen_coder_0.5b';
  static const String coder = 'qwen_coder_1.5b';
  static const String reasoner = 'deepseek_r1_1.5b';

  /// Para cada rol, los modelos por orden de preferencia. El orquestador usa el
  /// primero que esté instalado y quepa en la RAM del equipo.
  static const Map<AgentRole, List<String>> chains = {
    AgentRole.general: [llama, qwenChat, qwenSmall],
    AgentRole.code: [coder, coderSmall, qwenChat, llama, qwenSmall],
    AgentRole.reasoning: [reasoner, qwenChat, llama, qwenSmall],
    // "Rápido" no necesita un modelo propio: usa un prompt corto y pocas palabras.
    AgentRole.quick: [llama, qwenChat, qwenSmall],
  };

  static List<LocalModel> build() => [
        LocalModel(
          id: llama,
          name: 'Llama 3.2 1B Instruct',
          size: '808 MB',
          requiredRamGb: 2.5,
          urlGguf:
              'https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/main/Llama-3.2-1B-Instruct-Q4_K_M.gguf',
          badge: 'GENERAL',
          badgeColor: const Color(0xFF00B4D8),
          description:
              'Conversación y redacción. Optimizado por Meta para móviles con RAM ajustada.',
          template: PromptTemplate.llama3,
          roles: const {AgentRole.general},
        ),
        LocalModel(
          id: qwenSmall,
          name: 'Qwen 2.5 0.5B',
          size: '491 MB',
          requiredRamGb: 1.5,
          urlGguf:
              'https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf',
          badge: 'RÁPIDO',
          badgeColor: const Color(0xFF2ECC71),
          description:
              'Respuestas casi instantáneas con RAM mínima. Ideal para saludos y preguntas cortas.',
          roles: const {AgentRole.general, AgentRole.quick},
        ),
        LocalModel(
          id: qwenChat,
          name: 'Qwen 2.5 1.5B',
          size: '1.1 GB',
          requiredRamGb: 3.0,
          urlGguf:
              'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf',
          badge: 'EQUILIBRADO',
          badgeColor: const Color(0xFF4CC9F0),
          description:
              'Buen español y respuestas más completas que los modelos de 0.5B.',
          roles: const {AgentRole.general, AgentRole.quick},
        ),
        LocalModel(
          id: coderSmall,
          name: 'Qwen 2.5 Coder 0.5B',
          size: '491 MB',
          requiredRamGb: 1.5,
          urlGguf:
              'https://huggingface.co/Qwen/Qwen2.5-Coder-0.5B-Instruct-GGUF/resolve/main/qwen2.5-coder-0.5b-instruct-q4_k_m.gguf',
          badge: 'CÓDIGO LIGERO',
          badgeColor: const Color(0xFFFFB703),
          description:
              'Especialista en programación para equipos de gama baja.',
          roles: const {AgentRole.code},
        ),
        LocalModel(
          id: coder,
          name: 'Qwen 2.5 Coder 1.5B',
          size: '1.1 GB',
          requiredRamGb: 3.0,
          urlGguf:
              'https://huggingface.co/Qwen/Qwen2.5-Coder-1.5B-Instruct-GGUF/resolve/main/qwen2.5-coder-1.5b-instruct-q4_k_m.gguf',
          badge: 'CÓDIGO',
          badgeColor: const Color(0xFFFFB703),
          description:
              'Especialista en programar, depurar y explicar código en muchos lenguajes.',
          roles: const {AgentRole.code},
        ),
        LocalModel(
          id: reasoner,
          name: 'DeepSeek R1 Distill 1.5B',
          size: '1.1 GB',
          requiredRamGb: 3.8,
          urlGguf:
              'https://huggingface.co/bartowski/DeepSeek-R1-Distill-Qwen-1.5B-GGUF/resolve/main/DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf',
          badge: 'RAZONAMIENTO',
          badgeColor: const Color(0xFF9D4EDD),
          description:
              'Razona paso a paso matemáticas, lógica y problemas complejos antes de responder.',
          template: PromptTemplate.deepseek,
          roles: const {AgentRole.reasoning},
        ),
      ];

  static LocalModel? byId(List<LocalModel> models, String? id) {
    for (final m in models) {
      if (m.id == id) return m;
    }
    return null;
  }
}
