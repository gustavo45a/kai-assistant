import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/storage_service.dart';

void main() {
  test('volumeName extrae el nombre de la tarjeta de la ruta', () {
    expect(
        StorageService.volumeName(
            '/storage/ABCD-1234/Android/data/com.tuproyecto.kai.kai_app/files'),
        'ABCD-1234');
  });

  test('el almacenamiento compartido interno no cuenta como tarjeta', () {
    expect(
        StorageService.isPrimaryVolume(
            '/storage/emulated/0/Android/data/x/files'),
        isTrue);
    expect(
        StorageService.isPrimaryVolume(
            '/storage/ABCD-1234/Android/data/x/files'),
        isFalse);
  });
}
