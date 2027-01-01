import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../models/app_theme.dart';
import '../../services/z_image_service.dart';
import '../widgets/chat/chat_style.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

/// Convierte la descripción del usuario (en español) en un prompt de imagen en inglés.
/// Devuelve null si no se pudo (entonces se usa el texto tal cual).
typedef PromptTranslator = Future<String?> Function(String text);

/// Estudio de imágenes: genera imágenes 100 % locales con el motor Z (SD-Turbo).
class ImageStudioScreen extends StatefulWidget {
  final AppThemeStyle theme;
  final PromptTranslator? translate;
  final int threads;

  const ImageStudioScreen(
      {super.key, required this.theme, this.translate, this.threads = 4});

  @override
  State<ImageStudioScreen> createState() => _ImageStudioScreenState();
}

enum _Phase { checking, unavailable, needsModel, downloading, ready }

class _ImageStudioScreenState extends State<ImageStudioScreen> {
  final _service = ZImageService.instance;
  final _controller = TextEditingController();
  _Phase _phase = _Phase.checking;
  double _dlProgress = 0;
  CancelToken? _cancel;
  String? _error;

  int _size = 384;
  bool _improve = true;
  bool _generating = false;
  ZImageProgress? _progress;
  String? _usedPrompt;
  final List<String> _images = [];

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    if (!await _service.isAvailable()) {
      if (mounted) setState(() => _phase = _Phase.unavailable);
      return;
    }
    final installed = await _service.isInstalled();
    if (mounted)
      setState(() => _phase = installed ? _Phase.ready : _Phase.needsModel);
  }

  Future<void> _download() async {
    setState(() {
      _phase = _Phase.downloading;
      _dlProgress = 0;
      _error = null;
    });
    _cancel = CancelToken();
    try {
      await _service.download((p) {
        if (mounted) setState(() => _dlProgress = p);
      }, cancel: _cancel);
      if (mounted) setState(() => _phase = _Phase.ready);
    } catch (e) {
      if (!mounted) return;
      final cancelled = e is DioException && CancelToken.isCancel(e);
      setState(() {
        _phase = _Phase.needsModel;
        _error = cancelled
            ? null
            : 'La descarga falló. Revisa tu conexión y vuelve a intentarlo (se reanuda donde quedó).';
      });
    }
  }

  Future<void> _generate() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _generating) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _generating = true;
      _error = null;
      _progress = const ZImageProgress(0, 3, 'Preparando…');
    });
    var prompt = text;
    if (_improve && widget.translate != null) {
      setState(
          () => _progress = const ZImageProgress(0, 3, 'Traduciendo tu idea…'));
      try {
        final t = await widget.translate!(text);
        if (t != null && t.trim().isNotEmpty) prompt = t.trim();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _usedPrompt = prompt);
    final path = await _service.generate(
      prompt,
      size: _size,
      steps: 1,
      threads: widget.threads,
      onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    if (!mounted) return;
    setState(() {
      _generating = false;
      _progress = null;
      if (path != null) {
        _images.insert(0, path);
      } else {
        _error =
            'No se pudo generar la imagen (o la cancelaste). Si el dispositivo se queda sin memoria, prueba un tamaño menor.';
      }
    });
  }

  @override
  void dispose() {
    _cancel?.cancel();
    if (_generating) _service.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeConfig.getTheme(widget.theme);
    final colors = ChatColors.of(theme);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        elevation: 0,
        foregroundColor: colors.text,
        title: Text('Estudio de imágenes',
            style: TextStyle(
                color: colors.text, fontSize: 18, fontWeight: FontWeight.w600)),
      ),
      body: SafeArea(child: _body(colors)),
    );
  }

  Widget _card(ChatColors colors, {required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: colors.raised(),
        child: child,
      );

  Widget _body(ChatColors colors) {
    switch (_phase) {
      case _Phase.checking:
        return const Center(child: CircularProgressIndicator());
      case _Phase.unavailable:
        return Padding(
          padding: const EdgeInsets.all(20),
          child: _card(
            colors,
            child: Text(
              'Esta compilación no incluye el generador de imágenes del motor Z. Instala la versión completa desde la página oficial.',
              style: TextStyle(color: colors.muted, height: 1.4),
            ),
          ),
        );
      case _Phase.needsModel:
      case _Phase.downloading:
        final mb = (ZImageService.totalBytes / (1024 * 1024)).round();
        return ListView(padding: const EdgeInsets.all(20), children: [
          _card(
            colors,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(HubIcons.image_rounded, color: colors.accent),
                const SizedBox(width: 10),
                Text('Modelo de imágenes',
                    style: TextStyle(
                        color: colors.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 10),
              Text(
                'Z dibuja imágenes en tu dispositivo, sin internet ni nube. Hace falta descargar el modelo una sola vez (~$mb MB). '
                'Usa Wi-Fi y deja la app abierta.',
                style: TextStyle(color: colors.muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              if (_phase == _Phase.downloading) ...[
                LinearProgressIndicator(
                    value: _dlProgress, color: colors.accent),
                const SizedBox(height: 6),
                Text('Descargando… ${(_dlProgress * 100).toStringAsFixed(0)} %',
                    style: TextStyle(color: colors.muted, fontSize: 12)),
                const SizedBox(height: 10),
                OutlinedButton(
                    onPressed: () => _cancel?.cancel(),
                    child: const Text('Cancelar')),
              ] else
                FilledButton.icon(
                  onPressed: _download,
                  icon: const Icon(HubIcons.download_rounded, size: 18),
                  label: const Text('Descargar modelo'),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: const TextStyle(
                        color: Color(0xFFFF6B6B), fontSize: 13)),
              ],
            ]),
          ),
        ]);
      case _Phase.ready:
        return ListView(padding: const EdgeInsets.all(16), children: [
          _card(
            colors,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: _controller,
                enabled: !_generating,
                minLines: 2,
                maxLines: 4,
                style: TextStyle(color: colors.text),
                decoration: InputDecoration(
                  hintText:
                      'Describe la imagen: "un gato astronauta en la luna, estilo óleo"',
                  hintStyle: TextStyle(color: colors.muted, fontSize: 14),
                  filled: true,
                  fillColor: colors.surface,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: [
                for (final s in const [
                  (256, 'Rápida 256'),
                  (384, 'Equilibrada 384'),
                  (512, 'Calidad 512')
                ])
                  ChoiceChip(
                    label: Text(s.$2),
                    selected: _size == s.$1,
                    onSelected: _generating
                        ? null
                        : (_) => setState(() => _size = s.$1),
                  ),
              ]),
              if (widget.translate != null)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _improve,
                  onChanged:
                      _generating ? null : (v) => setState(() => _improve = v),
                  activeTrackColor: colors.accent,
                  title: Text('Mejorar con IA',
                      style: TextStyle(color: colors.text, fontSize: 14)),
                  subtitle: Text(
                      'Vantablack Hub traduce y enriquece tu descripción (el modelo de imágenes entiende mejor el inglés).',
                      style: TextStyle(color: colors.muted, fontSize: 12)),
                ),
              const SizedBox(height: 8),
              if (_generating) ...[
                LinearProgressIndicator(
                    value: _progress?.fraction, color: colors.accent),
                const SizedBox(height: 6),
                Text(_progress?.message ?? '',
                    style: TextStyle(color: colors.muted, fontSize: 12)),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: _service.cancel, child: const Text('Cancelar')),
              ] else
                FilledButton.icon(
                  onPressed: _generate,
                  icon: const Icon(HubIcons.auto_awesome_rounded, size: 18),
                  label: const Text('Generar imagen'),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!,
                    style: const TextStyle(
                        color: Color(0xFFFF6B6B), fontSize: 13)),
              ],
            ]),
          ),
          if (_usedPrompt != null && _images.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Prompt usado: $_usedPrompt',
                style: TextStyle(color: colors.muted, fontSize: 12)),
          ],
          for (final p in _images) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child:
                  Image.file(File(p), fit: BoxFit.cover, gaplessPlayback: true),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child:
                  Text(p, style: TextStyle(color: colors.muted, fontSize: 10)),
            ),
          ],
        ]);
    }
  }
}
