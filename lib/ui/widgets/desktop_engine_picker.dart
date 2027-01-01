import 'package:flutter/material.dart';
import '../../services/desktop/llama_server_manager.dart';
import '../../services/orchestrator/orchestrator_settings.dart';
import 'chat/chat_style.dart';

/// PC: motor con la tarjeta gráfica (llama-server + Vulkan). Muestra qué GPU se usa y deja desactivarla.
class DesktopEnginePicker extends StatefulWidget {
  final ChatColors colors;
  final OrchestratorSettings settings;
  const DesktopEnginePicker(
      {super.key, required this.colors, required this.settings});

  @override
  State<DesktopEnginePicker> createState() => _DesktopEnginePickerState();
}

class _DesktopEnginePickerState extends State<DesktopEnginePicker> {
  final _m = LlamaServerManager.instance;
  bool _hasBinary = false;
  bool _downloading = false;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _m.addListener(_changed);
    _check();
  }

  Future<void> _check() async {
    final b = await _m.findBinary();
    if (mounted) setState(() => _hasBinary = b != null);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _m.removeListener(_changed);
    super.dispose();
  }

  Future<void> _download() async {
    setState(() {
      _downloading = true;
      _error = null;
      _progress = 0;
    });
    try {
      await _m.downloadBinary(onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      _hasBinary = true;
    } catch (e) {
      _error = 'No se pudo descargar el motor. Revisa tu conexión. ($e)';
    }
    if (mounted) setState(() => _downloading = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Motor de PC',
          style: TextStyle(
              color: c.text, fontSize: 15, fontWeight: FontWeight.w500)),
      const SizedBox(height: 4),
      Text(
        'Usa llama.cpp con Vulkan para cargar el modelo en la memoria de tu tarjeta gráfica (NVIDIA, AMD o Intel). Si no hay GPU compatible, usa la CPU.',
        style: TextStyle(color: c.muted, fontSize: 12.5),
      ),
      SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        value: widget.settings.gpu,
        onChanged: (v) async {
          await widget.settings.setGpu(v);
          await _m
              .stop(); // el modelo se vuelve a cargar con el ajuste nuevo en el próximo mensaje
        },
        activeTrackColor: c.accent,
        title: Text('Usar la tarjeta gráfica (VRAM)',
            style: TextStyle(color: c.text, fontSize: 14)),
      ),
      if (_m.status.isNotEmpty)
        Text('Estado: ${_m.status}',
            style: TextStyle(color: c.accent, fontSize: 12.5)),
      if (_downloading) ...[
        const SizedBox(height: 6),
        LinearProgressIndicator(value: _progress, color: c.accent),
      ] else
        TextButton.icon(
          onPressed: _download,
          icon: const Icon(Icons.download, size: 16),
          label: Text(_hasBinary
              ? 'Actualizar el motor de PC'
              : 'Descargar el motor de PC'),
        ),
      if (_error != null)
        Text(_error!,
            style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12)),
    ]);
  }
}
