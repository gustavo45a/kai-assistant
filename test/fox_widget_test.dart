import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// El widget del zorrito: 28 cuadros, layouts que los reproducen en bucle y registro en el manifiesto.
void main() {
  const res = 'android/app/src/main/res';

  test('hay 28 cuadros PNG del widget', () {
    for (var i = 1; i <= 28; i++) {
      final f = File(
          '$res/drawable-nodpi/fox_frame_${i.toString().padLeft(2, '0')}.png');
      expect(f.existsSync(), isTrue, reason: 'falta ${f.path}');
      expect(f.lengthSync(), lessThan(60 * 1024),
          reason: 'cuadro demasiado pesado');
    }
  });

  test('cada layout reproduce los 28 cuadros en un ViewFlipper automático', () {
    for (final entry
        in {'fox_widget': '2000', 'fox_widget_fast': '450'}.entries) {
      final xml = File('$res/layout/${entry.key}.xml').readAsStringSync();
      expect(xml, contains('<ViewFlipper'));
      expect(xml, contains('android:autoStart="true"'));
      expect(xml, contains('android:flipInterval="${entry.value}"'));
      for (var i = 1; i <= 28; i++) {
        expect(xml,
            contains('@drawable/fox_frame_${i.toString().padLeft(2, '0')}"'));
      }
      expect(xml, contains('android:scaleType="fitCenter"'));
      expect(xml, contains('android:clipToOutline="true"'));
    }
  });

  test('fondo morado #5B2A86 con esquinas redondeadas', () {
    final bg = File('$res/drawable/fox_widget_bg.xml').readAsStringSync();
    expect(bg.toUpperCase(), contains('#5B2A86'));
    expect(bg, contains('fox_widget_radius'));
    expect(File('$res/values-v31/fox_widget.xml').readAsStringSync(),
        contains('system_app_widget_background_radius'));
  });

  test(
      'el widget es redimensionable, sin actualizaciones periódicas y está en el manifiesto',
      () {
    final info = File('$res/xml/fox_widget_info.xml').readAsStringSync();
    expect(info, contains('android:resizeMode="horizontal|vertical"'));
    expect(info, contains('android:updatePeriodMillis="0"'));
    expect(info, contains('android:targetCellWidth="2"'));
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('.FoxWidgetProvider'));
    expect(manifest, contains('.FoxWidgetFastProvider'));
  });
}
