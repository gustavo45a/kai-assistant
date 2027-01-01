import 'package:flutter/material.dart';
import '../../services/z_engine_service.dart';
import '../../models/agent_role.dart';
import '../../models/app_theme.dart';
import '../../models/local_model.dart';
import '../../services/orchestrator/model_catalog.dart';
import '../../services/orchestrator/orchestrator_settings.dart';
import 'chat/chat_style.dart';
import 'storage_picker.dart';
import 'desktop_engine_picker.dart';
import '../../services/desktop/llama_server_manager.dart';
import 'wiki_pack_picker.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Selector de especialidad para un mensaje: Auto o una especialidad fija.
Future<void> showRolePicker(BuildContext context, AppThemeData theme,
    AgentRole? current, ValueChanged<AgentRole?> onSelected) {
  final colors = ChatColors.of(theme);
  return showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      Widget option(
          {required IconData icon,
          required String title,
          required String subtitle,
          required bool selected,
          required VoidCallback onTap}) {
        return ListTile(
          leading: Icon(icon, color: selected ? colors.accent : colors.muted),
          title: Text(title,
              style:
                  TextStyle(color: colors.text, fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle,
              style: TextStyle(color: colors.muted, fontSize: 12.5)),
          trailing: selected
              ? Icon(HubIcons.check_rounded, color: colors.accent)
              : null,
          onTap: () {
            Navigator.pop(sheetContext);
            onTap();
          },
        );
      }

      return SheetSurface(
        colors: colors,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                      color: colors.divider,
                      borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('¿Quién responde?',
                      style: TextStyle(
                          color: colors.text,
                          fontSize: 20,
                          fontWeight: FontWeight.w700)),
                ),
              ),
              option(
                icon: HubIcons.auto_awesome_rounded,
                title: 'Automático',
                subtitle:
                    'Vantablack Hub elige el mejor especialista para cada mensaje.',
                selected: current == null,
                onTap: () => onSelected(null),
              ),
              for (final role in AgentRole.values)
                option(
                  icon: role.icon,
                  title: role.label,
                  subtitle: role.description,
                  selected: current == role,
                  onTap: () => onSelected(role),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

/// Ajustes del orquestador: especialistas, modelos de cada uno e internet.
Future<void> showOrchestratorSheet(
  BuildContext context,
  AppThemeData theme, {
  required List<LocalModel> models,
  required double totalRamGb,
  required void Function(LocalModel model) onDownload,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => OrchestratorSheet(
        theme: theme,
        models: models,
        totalRamGb: totalRamGb,
        onDownload: onDownload),
  );
}

class OrchestratorSheet extends StatelessWidget {
  final AppThemeData theme;
  final List<LocalModel> models;
  final double totalRamGb;
  final void Function(LocalModel model) onDownload;

  const OrchestratorSheet(
      {super.key,
      required this.theme,
      required this.models,
      required this.totalRamGb,
      required this.onDownload});

  /// ¿Este modelo puede atender el rol? "Rápido" lo atiende cualquier modelo general.
  static bool _serves(LocalModel m, AgentRole role) =>
      m.roles.contains(role) ||
      (role == AgentRole.quick && m.roles.contains(AgentRole.general));

  /// Mejor modelo del rol que cabe en el equipo (el que Vantablack Hub usaría si estuviera instalado).
  LocalModel? _idealFor(AgentRole role) {
    for (final id in ModelCatalog.chains[role]!) {
      final m = ModelCatalog.byId(models, id);
      if (m != null && _serves(m, role) && m.requiredRamGb <= totalRamGb * 0.7)
        return m;
    }
    return null;
  }

  /// Modelo instalado que Vantablack Hub usará hoy para el rol (puede ser uno más ligero que el ideal).
  LocalModel? _activeFor(AgentRole role) {
    for (final id in ModelCatalog.chains[role]!) {
      final m = ModelCatalog.byId(models, id);
      if (m != null &&
          m.isDownloaded &&
          _serves(m, role) &&
          m.requiredRamGb <= totalRamGb * 0.7) return m;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ChatColors.of(theme);
    final settings = OrchestratorSettings.instance;

    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) {
        return SheetSurface(
          colors: colors,
          child: SafeArea(
            top: false,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              children: [
                Center(
                    child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                            color: colors.divider,
                            borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 18),
                Text('Orquestador',
                    style: TextStyle(
                        color: colors.text,
                        fontSize: 22,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  'Vantablack Hub reparte cada mensaje entre modelos especialistas y puede consultar internet.',
                  style: TextStyle(
                      color: colors.muted, fontSize: 13, height: 1.35),
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: settings.enabled,
                  onChanged: settings.setEnabled,
                  activeTrackColor: colors.accent,
                  title: Text('Elegir especialista automáticamente',
                      style: TextStyle(
                          color: colors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w500)),
                  subtitle: Text(
                    'Detecta si tu mensaje es de código, razonamiento o conversación y usa el modelo ideal.',
                    style: TextStyle(color: colors.muted, fontSize: 12.5),
                  ),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: settings.verify,
                  onChanged: settings.setVerify,
                  activeTrackColor: colors.accent,
                  title: Text('Autoverificación',
                      style: TextStyle(
                          color: colors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w500)),
                  subtitle: Text(
                    'El modelo revisa su propia respuesta antes de mostrarla y entrega la más precisa. Tarda más.',
                    style: TextStyle(color: colors.muted, fontSize: 12.5),
                  ),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: settings.debate,
                  onChanged: settings.setDebate,
                  activeTrackColor: colors.accent,
                  title: Text('Debate (código y razonamiento)',
                      style: TextStyle(
                          color: colors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w500)),
                  subtitle: Text(
                    'Un crítico ataca la respuesta y el modelo la defiende o la corrige antes de mostrarla. Es lo más lento.',
                    style: TextStyle(color: colors.muted, fontSize: 12.5),
                  ),
                ),
                // Solo aparece en compilaciones que traen el motor Z.
                FutureBuilder<bool>(
                  future: ZEngineService.instance.isAvailable(),
                  builder: (context, snap) {
                    if (snap.data != true) return const SizedBox.shrink();
                    return SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: settings.engine == EngineMode.auto,
                      onChanged: (v) => settings
                          .setEngine(v ? EngineMode.auto : EngineMode.llama),
                      activeTrackColor: colors.accent,
                      title: Text('Usar el motor Z',
                          style: TextStyle(
                              color: colors.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w500)),
                      subtitle: Text(
                        'Motor propio de Zynoox (Qwen, Llama y DeepSeek). Si un modelo no es compatible, se usa llama.cpp.',
                        style: TextStyle(color: colors.muted, fontSize: 12.5),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                if (LlamaServerManager.supported) ...[
                  DesktopEnginePicker(colors: colors, settings: settings),
                  const SizedBox(height: 12),
                ],
                StoragePicker(colors: colors),
                const SizedBox(height: 12),
                WikiPackPicker(colors: colors, settings: settings),
                const SizedBox(height: 8),
                Text('BÚSQUEDA EN INTERNET',
                    style: TextStyle(
                        color: colors.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<WebSearchMode>(
                    showSelectedIcon: false,
                    segments: [
                      for (final m in WebSearchMode.values)
                        ButtonSegment(value: m, label: Text(m.label)),
                    ],
                    selected: {settings.webSearch},
                    onSelectionChanged: (s) => settings.setWebSearch(s.first),
                    style: SegmentedButton.styleFrom(
                      selectedBackgroundColor:
                          colors.accent.withValues(alpha: 0.2),
                      selectedForegroundColor: colors.accent,
                      foregroundColor: colors.muted,
                      side: BorderSide(color: colors.divider),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(settings.webSearch.description,
                    style: TextStyle(
                        color: colors.text, fontSize: 13, height: 1.35)),
                const SizedBox(height: 4),
                Text(
                  settings.webSearch == WebSearchMode.off
                      ? ''
                      : 'Al buscar solo se envía el texto de la consulta a DuckDuckGo (o Wikipedia). Tu historial, nombre y recuerdos nunca salen del dispositivo.',
                  style: TextStyle(
                      color: colors.muted, fontSize: 12, height: 1.35),
                ),
                const SizedBox(height: 18),
                Text('ESPECIALISTAS',
                    style: TextStyle(
                        color: colors.muted,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6)),
                const SizedBox(height: 8),
                for (final role in AgentRole.values)
                  _RoleTile(
                      role: role,
                      ideal: _idealFor(role),
                      active: _activeFor(role),
                      colors: colors,
                      onDownload: onDownload),
                const SizedBox(height: 6),
                Text(
                  'Vantablack Hub mantiene un solo modelo en memoria para cuidar tu RAM; cambiar de especialista tarda unos segundos.',
                  style: TextStyle(
                      color: colors.muted, fontSize: 12, height: 1.35),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RoleTile extends StatelessWidget {
  final AgentRole role;
  final LocalModel? ideal;
  final LocalModel? active;
  final ChatColors colors;
  final void Function(LocalModel model) onDownload;

  const _RoleTile(
      {required this.role,
      required this.ideal,
      required this.active,
      required this.colors,
      required this.onDownload});

  @override
  Widget build(BuildContext context) {
    final best = ideal;
    Widget trailing;
    String subtitle;
    if (best == null) {
      subtitle = 'Ningún modelo cabe en la memoria de tu equipo.';
      trailing = const SizedBox.shrink();
    } else if (active != null && active!.id == best.id) {
      subtitle = '${best.name} · instalado';
      trailing =
          Icon(HubIcons.check_circle_rounded, color: colors.accent, size: 22);
    } else if (active != null) {
      // Hay uno más ligero instalado: Vantablack Hub ya lo usa y se ofrece el mejor como mejora.
      subtitle = 'Usa ${active!.name} · mejor: ${best.name} (${best.size})';
      trailing = TextButton(
        onPressed: () => onDownload(best),
        child: Text('Mejorar',
            style: TextStyle(color: colors.accent, fontSize: 13)),
      );
    } else {
      subtitle = '${best.name} · ${best.size}';
      trailing = TextButton(
        onPressed: () => onDownload(best),
        child: Text('Descargar',
            style: TextStyle(color: colors.accent, fontSize: 13)),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.only(left: 14, right: 6, top: 8, bottom: 8),
      decoration: colors.raised(radius: 16),
      child: Row(
        children: [
          Icon(role.icon, color: colors.accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(role.label,
                    style: TextStyle(
                        color: colors.text,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: TextStyle(color: colors.muted, fontSize: 12.5)),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}
