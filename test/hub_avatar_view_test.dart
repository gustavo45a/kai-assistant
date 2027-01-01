import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vantablack_hub/models/hub_persona.dart';
import 'package:vantablack_hub/ui/widgets/hub_avatar_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HubAvatarView Widget Tests', () {
    testWidgets(
        'Renders fallback avatar with emotion icon when sprite is absent',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: HubAvatarView(
              emotion: HubEmotion.thinking,
              isThinking: true,
              size: 48,
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(HubAvatarView), findsOneWidget);
      expect(find.byType(AnimatedSwitcher), findsOneWidget);
      expect(find.byIcon(HubEmotion.thinking.fallbackIcon), findsOneWidget);
    });

    testWidgets('Displays label and reacts to emotion change smoothly',
        (WidgetTester tester) async {
      HubEmotion currentEmotion = HubEmotion.neutral;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    HubAvatarView(
                      emotion: currentEmotion,
                      showLabel: true,
                      size: 40,
                    ),
                    ElevatedButton(
                      onPressed: () {
                        setState(() {
                          currentEmotion = HubEmotion.happy;
                        });
                      },
                      child: const Text("Change Emotion"),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text("Vantablack Hub"), findsOneWidget);
      expect(find.text("Neutral"), findsOneWidget);

      await tester.tap(find.text("Change Emotion"));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text("Feliz"), findsOneWidget);
      expect(find.byIcon(HubEmotion.happy.fallbackIcon), findsOneWidget);
    });
  });
}
