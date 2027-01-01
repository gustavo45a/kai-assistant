import 'package:flutter/material.dart';
import '../../../models/agent_role.dart';
import '../../../services/orchestrator/orchestrator_settings.dart';
import 'chat_style.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Caja de texto inferior estilo Claude/Gemini.
///
/// Escucha el [controller] por su cuenta, así que escribir solo redibuja este
/// widget y no toda la pantalla de chat (antes cada tecla reconstruía todo).
class ChatComposer extends StatelessWidget {
  final TextEditingController controller;
  final ChatColors colors;
  final bool isGenerating;
  final bool isListening;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onMic;
  final VoidCallback onAttach;

  /// Modo de búsqueda en internet y especialidad elegida a mano (null = automática).
  final WebSearchMode webMode;
  final VoidCallback? onWebTap;
  final AgentRole? forcedRole;
  final VoidCallback? onRoleTap;

  const ChatComposer({
    super.key,
    required this.controller,
    required this.colors,
    required this.isGenerating,
    required this.isListening,
    required this.onSend,
    required this.onStop,
    required this.onMic,
    required this.onAttach,
    this.webMode = WebSearchMode.auto,
    this.onWebTap,
    this.forcedRole,
    this.onRoleTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
      decoration: colors.raised(radius: 28, level: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: controller,
            minLines: 1,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: colors.text, fontSize: 16, height: 1.4),
            cursorColor: colors.accent,
            decoration: InputDecoration(
              hintText:
                  isListening ? 'Te escucho…' : 'Pregúntale a Vantablack Hub',
              hintStyle: TextStyle(color: colors.muted, fontSize: 16),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.only(bottom: 6, right: 8),
            ),
            onSubmitted: (_) {
              if (!isGenerating) onSend();
            },
          ),
          Row(
            children: [
              _RoundIcon(
                icon: HubIcons.add_rounded,
                tooltip: 'Herramientas, fotos y documentos',
                color: colors.text,
                background: colors.surfaceHigh,
                onTap: isGenerating ? null : onAttach,
              ),
              const SizedBox(width: 6),
              _ModeChip(
                icon: _webIcon(webMode),
                label: webMode == WebSearchMode.off
                    ? null
                    : (webMode == WebSearchMode.always ? 'Web' : 'Auto'),
                tooltip: 'Búsqueda en internet: ${webMode.label}',
                active: webMode != WebSearchMode.off,
                filled: webMode == WebSearchMode.always,
                colors: colors,
                onTap: isGenerating ? null : onWebTap,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _ModeChip(
                    icon: forcedRole?.icon ?? HubIcons.auto_awesome_rounded,
                    label: forcedRole?.label ?? 'Auto',
                    tooltip: forcedRole == null
                        ? 'Vantablack Hub elige el especialista'
                        : 'Especialista: ${forcedRole!.label}',
                    active: forcedRole != null,
                    filled: false,
                    colors: colors,
                    onTap: isGenerating ? null : onRoleTap,
                  ),
                ),
              ),
              _RoundIcon(
                icon: isListening
                    ? HubIcons.mic_rounded
                    : HubIcons.mic_none_rounded,
                tooltip: isListening ? 'Detener dictado' : 'Dictar por voz',
                color: isListening ? Colors.redAccent : colors.muted,
                background: Colors.transparent,
                onTap: isGenerating ? null : onMic,
              ),
              const SizedBox(width: 4),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  final hasText = value.text.trim().isNotEmpty;
                  if (isGenerating) {
                    return _RoundIcon(
                      icon: HubIcons.stop_rounded,
                      tooltip: 'Detener respuesta',
                      color: colors.background,
                      background: colors.text,
                      onTap: onStop,
                    );
                  }
                  return _RoundIcon(
                    icon: HubIcons.arrow_upward_rounded,
                    tooltip: 'Enviar',
                    color: hasText ? colors.background : colors.muted,
                    background: hasText ? colors.text : colors.surfaceHigh,
                    onTap: hasText ? onSend : null,
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

IconData _webIcon(WebSearchMode mode) => mode == WebSearchMode.off
    ? HubIcons.public_off_rounded
    : HubIcons.language_rounded;

/// Pastilla pequeña para los modos del chat (internet y especialidad).
class _ModeChip extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final bool active;
  final bool filled;
  final ChatColors colors;
  final VoidCallback? onTap;

  const _ModeChip({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.active,
    required this.filled,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg =
        filled ? colors.background : (active ? colors.accent : colors.muted);
    final bg = filled
        ? colors.accent
        : (active ? colors.accent.withValues(alpha: 0.14) : colors.surfaceHigh);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(19),
        child: InkWell(
          borderRadius: BorderRadius.circular(19),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: label == null ? 10 : 12, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 18,
                    color: fg.withValues(alpha: onTap == null ? 0.45 : 1)),
                if (label != null) ...[
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: fg.withValues(alpha: onTap == null ? 0.45 : 1),
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final Color background;
  final VoidCallback? onTap;

  const _RoundIcon({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.background,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(icon,
                size: 22,
                color: onTap == null ? color.withValues(alpha: 0.4) : color),
          ),
        ),
      ),
    );
  }
}
