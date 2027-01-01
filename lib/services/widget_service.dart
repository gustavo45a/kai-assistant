import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Resultado de consultar al sistema por los widgets de la app.
class WidgetInfo {
  final int
      providers; // widgets de la app que Android tiene registrados (-1 si no se pudo saber)
  final bool pinSupported; // ¿el lanzador permite fijar un widget desde la app?
  final String manufacturer;
  const WidgetInfo(this.providers, this.pinSupported, this.manufacturer);
}

/// Widget del zorrito: fijarlo desde la app (sin pasar por la lista de widgets del lanzador).
class WidgetService {
  static final WidgetService instance = WidgetService();
  WidgetService();

  static const MethodChannel _channel = MethodChannel('hub/widget');

  Future<WidgetInfo?> info() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('info');
      if (m == null) return null;
      return WidgetInfo((m['providers'] as num?)?.toInt() ?? -1,
          m['pinSupported'] == true, (m['manufacturer'] as String?) ?? '');
    } on MissingPluginException {
      return null; // plataforma sin widgets (Windows, pruebas)
    } catch (e) {
      debugPrint('WidgetService.info: $e');
      return null;
    }
  }

  /// Pide a Android fijar el widget en la pantalla de inicio. True si el sistema aceptó la solicitud
  /// (el usuario aún debe confirmar en el cuadro que muestra el lanzador).
  Future<bool> pin({bool fast = false}) async {
    try {
      return (await _channel.invokeMethod<bool>('pin', {'fast': fast})) ??
          false;
    } catch (e) {
      debugPrint('WidgetService.pin: $e');
      return false;
    }
  }
}
