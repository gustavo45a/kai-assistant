import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../models/agent_role.dart';
import '../../../services/orchestrator/web_search_service.dart';
import 'chat_style.dart';
import 'hub_markdown.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Mensaje del usuario: burbuja discreta alineada a la derecha.
class UserMessageBubble extends StatelessWidget {
  final String text;
  final ChatColors colors;
  final double maxWidth;

  const UserMessageBubble(
      {super.key,
      required this.text,
      required this.colors,
      required this.maxWidth});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: GestureDetector(
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: text));
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
                content: Text('Mensaje copiado'),
                duration: Duration(seconds: 1)),
          );
        },
        child: Container(
          constraints: BoxConstraints(maxWidth: maxWidth),
          margin: const EdgeInsets.only(top: 18, bottom: 6, left: 40),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: colors.raised(radius: 22, base: colors.userBubble),
          child: Text(text,
              style: TextStyle(color: colors.text, fontSize: 15, height: 1.45)),
        ),
      ),
    );
  }
}

/// Respuesta de Vantablack Hub sin burbuja, a todo el ancho, con pasos, fuentes y acciones.
class AssistantMessageView extends StatelessWidget {
  final String text;
  final ChatColors colors;
  final bool isStreaming;
  final VoidCallback? onSpeak;

  /// Especialidad con la que se respondió (se muestra si no es la general).
  final AgentRole? role;
  final String? modelName;
  final List<WebSource> sources;

  /// Por qué no se pudo buscar en internet.
  final String? webError;

  /// Paso en curso mientras se genera ("Buscando en internet…").
  final String? status;

  /// El modelo de razonamiento todavía está pensando.
  final bool isThinking;

  /// Especialista recomendado que falta instalar.
  final String? suggestion;
  final VoidCallback? onSuggestionTap;
  final ValueChanged<WebSource>? onOpenSource;

  const AssistantMessageView({
    super.key,
    required this.text,
    required this.colors,
    this.isStreaming = false,
    this.onSpeak,
    this.role,
    this.modelName,
    this.sources = const [],
    this.webError,
    this.status,
    this.isThinking = false,
    this.suggestion,
    this.onSuggestionTap,
    this.onOpenSource,
  });

  @override
  Widget build(BuildContext context) {
    final waiting = isStreaming && (text.isEmpty || text == '...');
    final showRole = role != null && role != AgentRole.general;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              HubMark(colors: colors, size: 20),
              if (showRole) ...[
                const SizedBox(width: 10),
                RoleChip(role: role!, colors: colors),
              ],
              if (modelName != null &&
                  modelName!.isNotEmpty &&
                  (showRole || sources.isNotEmpty)) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    modelName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.muted, fontSize: 11.5),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (waiting) ...[
            Row(
              children: [
                TypingIndicator(color: colors.muted),
                if ((status ?? '').isNotEmpty || isThinking) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      isThinking ? 'Razonando…' : status!,
                      style: TextStyle(color: colors.muted, fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ] else
            HubMarkdown(text: text, colors: colors),
          if (isStreaming && !waiting && isThinking)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Razonando…',
                  style: TextStyle(color: colors.muted, fontSize: 12.5)),
            ),
          if (sources.isNotEmpty) ...[
            const SizedBox(height: 12),
            SourcesRow(sources: sources, colors: colors, onOpen: onOpenSource),
          ],
          if (webError != null && webError!.isNotEmpty && !isStreaming) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(HubIcons.wifi_off_rounded, size: 15, color: colors.muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'No pude buscar en internet. $webError Respondí con lo que sé.',
                    style: TextStyle(
                        color: colors.muted, fontSize: 12.5, height: 1.35),
                  ),
                ),
              ],
            ),
          ],
          if (!isStreaming && text.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                _ActionIcon(
                  icon: HubIcons.copy_rounded,
                  tooltip: 'Copiar',
                  color: colors.muted,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(
                          content: Text('Respuesta copiada'),
                          duration: Duration(seconds: 1)),
                    );
                  },
                ),
                if (onSpeak != null)
                  _ActionIcon(
                      icon: HubIcons.volume_up_rounded,
                      tooltip: 'Leer en voz alta',
                      color: colors.muted,
                      onTap: onSpeak!),
              ],
            ),
          ],
          if (suggestion != null && suggestion!.isNotEmpty && !isStreaming) ...[
            const SizedBox(height: 6),
            _SuggestionBanner(
                text: suggestion!, colors: colors, onTap: onSuggestionTap),
          ],
        ],
      ),
    );
  }
}

/// Pastilla con la especialidad que atendió el mensaje.
class RoleChip extends StatelessWidget {
  final AgentRole role;
  final ChatColors colors;

  const RoleChip({super.key, required this.role, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(role.icon, size: 13, color: colors.accent),
          const SizedBox(width: 4),
          Text(role.label,
              style: TextStyle(
                  color: colors.accent,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Fuentes de internet usadas, como pastillas numeradas que abren el enlace.
class SourcesRow extends StatelessWidget {
  final List<WebSource> sources;
  final ChatColors colors;
  final ValueChanged<WebSource>? onOpen;

  const SourcesRow(
      {super.key, required this.sources, required this.colors, this.onOpen});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(HubIcons.language_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 5),
            Text('Fuentes',
                style: TextStyle(
                    color: colors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < sources.length; i++)
              Tooltip(
                message: sources[i].title,
                child: Material(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: onOpen == null ? null : () => onOpen!(sources[i]),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('${i + 1}',
                                style: TextStyle(
                                    color: colors.accent,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                sources[i].domain.isEmpty
                                    ? sources[i].title
                                    : sources[i].domain,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: colors.text, fontSize: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SuggestionBanner extends StatelessWidget {
  final String text;
  final ChatColors colors;
  final VoidCallback? onTap;

  const _SuggestionBanner(
      {required this.text, required this.colors, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: colors.accent.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(HubIcons.download_rounded, size: 18, color: colors.accent),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(text,
                      style: TextStyle(
                          color: colors.text, fontSize: 13, height: 1.35))),
              Icon(HubIcons.chevron_right_rounded,
                  size: 20, color: colors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _ActionIcon(
      {required this.icon,
      required this.tooltip,
      required this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: 18, color: color),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
    );
  }
}

/// Tres puntos que laten mientras Vantablack Hub prepara la respuesta.
class TypingIndicator extends StatefulWidget {
  final Color color;

  const TypingIndicator({super.key, required this.color});

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              final phase = (_controller.value - i * 0.18) % 1.0;
              final t = phase < 0.5 ? phase * 2 : (1 - phase) * 2;
              return Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 5),
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.35 + 0.65 * t),
                  shape: BoxShape.circle,
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

/// Error de Vantablack Hub explicado en lenguaje claro, con opción de reintentar.
class ChatErrorCard extends StatelessWidget {
  final String message;
  final ChatColors colors;
  final VoidCallback? onRetry;

  const ChatErrorCard(
      {super.key, required this.message, required this.colors, this.onRetry});

  @override
  Widget build(BuildContext context) {
    const warning = Color(0xFFFFB4A9);
    return Container(
      margin: const EdgeInsets.only(top: 14, bottom: 4),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      decoration: BoxDecoration(
        color: Color.lerp(colors.surface, warning, 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: warning.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(HubIcons.error_outline_rounded,
                  color: warning, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(message,
                    style: TextStyle(
                        color: colors.text, fontSize: 14.5, height: 1.4)),
              ),
            ],
          ),
          if (onRetry != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onRetry,
                style: TextButton.styleFrom(foregroundColor: colors.text),
                icon: const Icon(HubIcons.refresh_rounded, size: 18),
                label: const Text('Reintentar'),
              ),
            ),
        ],
      ),
    );
  }
}
