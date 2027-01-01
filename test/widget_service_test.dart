import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/services/widget_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('hub/widget');

  test('sin plataforma Android, info devuelve null', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    expect(await WidgetService().info(), isNull);
    expect(await WidgetService().pin(), isFalse);
  });

  test('info y pin hablan con el canal', () async {
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'info')
        return {
          'providers': 2,
          'pinSupported': true,
          'manufacturer': 'samsung'
        };
      return true;
    });
    final s = WidgetService();
    final info = await s.info();
    expect(info!.providers, 2);
    expect(info.pinSupported, isTrue);
    expect(info.manufacturer, 'samsung');
    expect(await s.pin(fast: true), isTrue);
    expect(calls.last.arguments, {'fast': true});
  });
}
