import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/wiki/wikipack_service.dart';

void main() {
  test('el manifiesto se lee y suma los tamaños de las partes', () {
    final m = WikiPackManifest.fromJson({
      'version': 3,
      'articles': 1500000,
      'built': '2026-12-17',
      'source': 'Wikipedia',
      'parts': [
        {'name': 'wikipack_es.db.001', 'size': 1900000000, 'sha256': 'aa'},
        {'name': 'wikipack_es.db.002', 'size': 250000000, 'sha256': 'bb'},
      ],
    });
    expect(m.parts.length, 2);
    expect(m.totalBytes, 2150000000);
    expect(m.articles, 1500000);
    expect(m.parts.first.name, 'wikipack_es.db.001');
  });

  test('sin paquete, la consulta devuelve vacío sin fallar', () async {
    expect(await WikiPackService().lookup('¿Capital de Francia?'), isEmpty);
  });

  test('el paquete se descarga de la release wikipack-es', () {
    expect(WikiPackService.baseUrl, contains('/releases/download/wikipack-es'));
  });
}
