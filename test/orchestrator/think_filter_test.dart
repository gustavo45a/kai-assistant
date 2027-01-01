import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/orchestrator/think_filter.dart';

void main() {
  test('DeepSeek: empieza dentro del razonamiento y muestra solo la respuesta',
      () {
    final f = ThinkFilter(startsInside: true);
    f.add('Primero sumo 2 + 2.');
    expect(f.visible, isEmpty);
    expect(f.isThinking, isTrue);
    f.add(' Da 4.</think>\n\nLa respuesta es 4.');
    expect(f.isThinking, isFalse);
    expect(f.visible, 'La respuesta es 4.');
    expect(f.thinking, 'Primero sumo 2 + 2. Da 4.');
  });

  test('la etiqueta de cierre partida entre fragmentos no se filtra al usuario',
      () {
    final f = ThinkFilter(startsInside: true);
    for (final part in ['pienso', '</thi', 'nk>', 'Hola ', 'mundo']) {
      f.add(part);
    }
    expect(f.visible, 'Hola mundo');
    expect(f.thinking, 'pienso');
  });

  test('una etiqueta de apertura partida también se oculta', () {
    final f = ThinkFilter();
    for (final part in ['Antes ', '<thi', 'nk>oculto</think>', ' después']) {
      f.add(part);
    }
    expect(f.visible, 'Antes  después');
    expect(f.thinking, 'oculto');
  });

  test('un "<" suelto que no es etiqueta se conserva como texto', () {
    final f = ThinkFilter();
    f.add('si a <');
    f.add(' b entonces');
    expect(f.finish(), 'si a < b entonces');
  });

  test(
      'si nunca cierra el razonamiento no hay respuesta visible pero se conserva lo pensado',
      () {
    final f = ThinkFilter(startsInside: true);
    f.add('sigo pensando…');
    f.finish();
    expect(f.visible, isEmpty);
    expect(f.thinking, 'sigo pensando…');
  });

  test('sin etiquetas el texto pasa intacto', () {
    final f = ThinkFilter();
    f.add('Hola, ');
    f.add('¿cómo estás?');
    expect(f.finish(), 'Hola, ¿cómo estás?');
  });
}
