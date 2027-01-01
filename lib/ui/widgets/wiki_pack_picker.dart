import 'package:flutter/material.dart';
import '../../services/orchestrator/orchestrator_settings.dart';
import '../../services/wiki/wikipack_service.dart';
import 'chat/chat_style.dart';

/// Wikipedia sin conexión: descargar, usar y borrar el paquete local.
class WikiPackPicker extends StatefulWidget {
  final ChatColors colors;
  final OrchestratorSettings settings;
  const WikiPackPicker(
      {super.key, required this.colors, required this.settings});

  @override
  State<WikiPackPicker> createState() => _WikiPackPickerState();
}

class _WikiPackPickerState extends State<WikiPackPicker> {
  final _s = WikiPackService.instance;
  WikiPackManifest? _manifest;
  String? _manifestError;

  @override
  void initState() {
    super.initState();
    _s.addListener(_changed);
    _s.refresh().then((_) => _loadManifest());
  }

  Future<void> _loadManifest() async {
    if (_s.installed) return;
    try {
      final m = await _s.fetchManifest();
      if (mounted) setState(() => _manifest = m);
    } catch (_) {
      if (mounted)
        setState(() => _manifestError =
            'No se pudo consultar el tamaño (¿sin conexión?).');
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s.removeListener(_changed);
    super.dispose();
  }

  String _gb(int bytes) => '${(bytes / 1e9).toStringAsFixed(1)} GB';

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final title = Text('Wikipedia sin conexión',
        style: TextStyle(
            color: c.text, fontSize: 15, fontWeight: FontWeight.w500));
    Widget body;
    switch (_s.state) {
      case WikiPackState.installed:
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${_s.articles} artículos · versión de ${_s.built}. Vantablack Hub la consulta sin internet cuando le preguntas por datos, y cita el artículo.',
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: widget.settings.wiki,
            onChanged: widget.settings.setWiki,
            activeTrackColor: c.accent,
            title: Text('Usar en las respuestas',
                style: TextStyle(color: c.text, fontSize: 14)),
          ),
          TextButton.icon(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Borrar Wikipedia sin conexión'),
                  content: const Text(
                      'Se libera el espacio del paquete. Podrás descargarlo otra vez.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancelar')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Borrar')),
                  ],
                ),
              );
              if (ok == true) await _s.delete();
            },
            icon: const Icon(Icons.delete_outline, size: 16),
            label: const Text('Borrar paquete'),
          ),
        ]);
      case WikiPackState.downloading:
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LinearProgressIndicator(value: _s.progress, color: c.accent),
          const SizedBox(height: 6),
          Text(
              'Descargando… ${(_s.progress * 100).toStringAsFixed(0)} %. Usa Wi-Fi y deja la app abierta; si se corta, se reanuda.',
              style: TextStyle(color: c.muted, fontSize: 12.5)),
          TextButton(
              onPressed: _s.cancelDownload, child: const Text('Cancelar')),
        ]);
      case WikiPackState.unknown:
      case WikiPackState.notInstalled:
        final m = _manifest;
        body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            m == null
                ? 'Toda la Wikipedia en español, sin internet: datos más exactos y con fuentes. Se guarda donde elegiste el almacenamiento de modelos (tarjeta SD incluida).'
                : 'Toda la Wikipedia en español (${m.articles} artículos, ${_gb(m.totalBytes)}) para consultar sin internet: datos más exactos y con fuentes. Se guarda donde elegiste el almacenamiento de modelos.',
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
          if (_manifestError != null)
            Text(_manifestError!,
                style: TextStyle(color: c.muted, fontSize: 12)),
          if (_s.error != null)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_s.error!,
                    style: const TextStyle(
                        color: Color(0xFFFF6B6B), fontSize: 12.5))),
          const SizedBox(height: 6),
          FilledButton.icon(
            onPressed: _s.download,
            icon: const Icon(Icons.download, size: 18),
            label: Text(
                m == null ? 'Descargar' : 'Descargar (${_gb(m.totalBytes)})'),
          ),
        ]);
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [title, const SizedBox(height: 4), body]);
  }
}
