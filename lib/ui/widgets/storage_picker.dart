import 'package:flutter/material.dart';
import '../../services/storage_service.dart';
import 'chat/chat_style.dart';

/// Elegir dónde se guardan los modelos nuevos: almacenamiento interno o tarjeta SD / USB.
class StoragePicker extends StatefulWidget {
  final ChatColors colors;
  const StoragePicker({super.key, required this.colors});

  @override
  State<StoragePicker> createState() => _StoragePickerState();
}

class _StoragePickerState extends State<StoragePicker> {
  final _s = StorageService.instance;

  @override
  void initState() {
    super.initState();
    _s.addListener(_changed);
    _s.init(force: true);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _s.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final locs = _s.locations;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Almacenamiento de modelos',
          style: TextStyle(
              color: c.text, fontSize: 15, fontWeight: FontWeight.w500)),
      const SizedBox(height: 4),
      Text(
        _s.hasRemovable
            ? 'Elige dónde se guardan los modelos nuevos. Los que ya descargaste se siguen usando donde estén. Desde la tarjeta SD cargan algo más despacio.'
            : 'No se detectó ninguna tarjeta SD o USB. Insértala y se mostrará aquí.',
        style: TextStyle(color: c.muted, fontSize: 12.5),
      ),
      for (final l in locs)
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: l.id,
          groupValue: _s.selected.id,
          activeColor: c.accent,
          onChanged: (v) => _s.select(l.id),
          title: Text(l.label, style: TextStyle(color: c.text, fontSize: 14)),
          subtitle:
              Text(l.path, style: TextStyle(color: c.muted, fontSize: 10.5)),
        ),
      TextButton.icon(
        onPressed: () => _s.init(force: true),
        icon: const Icon(Icons.refresh, size: 16),
        label: const Text('Buscar tarjeta de nuevo'),
      ),
    ]);
  }
}
