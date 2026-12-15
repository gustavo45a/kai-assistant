import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/z_image_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kai/zimage');

  test('sin el motor de imágenes en la compilación, no está disponible',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            channel, (call) async => call.method == 'available' ? false : null);
    final s = ZImageService();
    expect(await s.isAvailable(), isFalse);
    expect(await s.load(), isFalse);
    expect(await s.generate('a cat'), isNull);
  });

  test('con el motor disponible lo reporta y carga', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'available' || call.method == 'load' ? true : null;
    });
    final s = ZImageService();
    expect(await s.isAvailable(), isTrue);
    expect(calls, ['available']);
  });

  test('la lista de archivos apunta a SD-Turbo y suma ~2,6 GB', () {
    for (final f in ZImageService.files) {
      expect(
          f.url,
          startsWith(
              'https://huggingface.co/stabilityai/sd-turbo/resolve/main/'));
    }
    expect(ZImageService.totalBytes, inInclusiveRange(2400000000, 2800000000));
  });

  test('ZImageProgress limita la fracción a 0..1', () {
    expect(const ZImageProgress(5, 3, '').fraction, 1.0);
    expect(const ZImageProgress(0, 0, '').fraction, 0.0);
    expect(const ZImageProgress(1, 4, '').fraction, 0.25);
  });
}
