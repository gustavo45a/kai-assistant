/// Separa el razonamiento `<think>…</think>` de la respuesta visible mientras llega el texto.
///
/// DeepSeek-R1 escribe primero sus pensamientos. Su plantilla de prompt termina con
/// `<think>\n`, así que el modelo ya empieza *dentro* del razonamiento ([startsInside]).
class ThinkFilter {
  static const String _open = '<think>';
  static const String _close = '</think>';

  final StringBuffer _visible = StringBuffer();
  final StringBuffer _thinking = StringBuffer();
  String _pending = '';
  bool _inThink;

  ThinkFilter({bool startsInside = false}) : _inThink = startsInside;

  /// Respuesta lista para mostrar (sin el razonamiento).
  String get visible => _visible.toString().trimLeft();

  /// Razonamiento acumulado.
  String get thinking => _thinking.toString().trim();

  /// Todavía está razonando (aún no cerró `</think>`).
  bool get isThinking => _inThink;

  void add(String chunk) {
    var text = _pending + chunk;
    _pending = '';
    while (text.isNotEmpty) {
      if (_inThink) {
        final end = text.indexOf(_close);
        if (end >= 0) {
          _thinking.write(text.substring(0, end));
          text = text.substring(end + _close.length);
          _inThink = false;
          continue;
        }
        final keep = _partialTagSuffix(text, _close);
        _thinking.write(text.substring(0, text.length - keep));
        _pending = text.substring(text.length - keep);
        return;
      } else {
        final start = text.indexOf(_open);
        if (start >= 0) {
          _visible.write(text.substring(0, start));
          text = text.substring(start + _open.length);
          _inThink = true;
          continue;
        }
        final keep = _partialTagSuffix(text, _open);
        _visible.write(text.substring(0, text.length - keep));
        _pending = text.substring(text.length - keep);
        return;
      }
    }
  }

  /// Vuelca lo retenido (una etiqueta incompleta al final) y devuelve el texto final.
  String finish() {
    if (_pending.isNotEmpty) {
      (_inThink ? _thinking : _visible).write(_pending);
      _pending = '';
    }
    return visible;
  }

  /// Longitud del mayor sufijo de [text] que podría ser el inicio de [tag].
  static int _partialTagSuffix(String text, String tag) {
    final max = text.length < tag.length - 1 ? text.length : tag.length - 1;
    for (var k = max; k > 0; k--) {
      if (text.endsWith(tag.substring(0, k))) return k;
    }
    return 0;
  }
}
