import 'package:flutter/material.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vantablack_hub/models/agent_role.dart';
import 'package:vantablack_hub/models/app_theme.dart';
import 'package:vantablack_hub/services/orchestrator/model_catalog.dart';
import 'package:vantablack_hub/services/orchestrator/orchestrator_settings.dart';
import 'package:vantablack_hub/services/orchestrator/web_search_service.dart';
import 'package:vantablack_hub/ui/widgets/chat/chat_composer.dart';
import 'package:vantablack_hub/ui/widgets/chat/chat_messages.dart';
import 'package:vantablack_hub/ui/widgets/chat/chat_style.dart';
import 'package:vantablack_hub/ui/widgets/orchestrator_sheet.dart';

final _theme = AppThemeConfig.getTheme(AppThemeStyle.vantablackGlass);
final _colors = ChatColors.of(_theme);

Widget host(Widget child) => MaterialApp(
    home: Scaffold(
        backgroundColor: _colors.background,
        body: SingleChildScrollView(child: child)));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AssistantMessageView', () {
    testWidgets('muestra la especialidad y el modelo cuando no es la general',
        (tester) async {
      await tester.pumpWidget(host(AssistantMessageView(
          text: 'Listo',
          colors: _colors,
          role: AgentRole.code,
          modelName: 'Qwen 2.5 Coder 1.5B')));
      expect(find.text('Código'), findsOneWidget);
      expect(find.text('Qwen 2.5 Coder 1.5B'), findsOneWidget);
    });

    testWidgets('con la especialidad general no muestra chip', (tester) async {
      await tester.pumpWidget(host(AssistantMessageView(
          text: 'Listo',
          colors: _colors,
          role: AgentRole.general,
          modelName: 'Llama')));
      expect(find.text('General'), findsNothing);
    });

    testWidgets('las fuentes se numeran y abren al tocarlas', (tester) async {
      WebSource? opened;
      const sources = [
        WebSource(
            title: 'Flutter', url: 'https://docs.flutter.dev/', snippet: 'x'),
        WebSource(
            title: 'Dart', url: 'https://www.dart.dev/guides', snippet: 'y'),
      ];
      await tester.pumpWidget(host(AssistantMessageView(
          text: 'Respuesta',
          colors: _colors,
          sources: sources,
          onOpenSource: (s) => opened = s)));
      expect(find.text('Fuentes'), findsOneWidget);
      expect(find.text('docs.flutter.dev'), findsOneWidget);
      expect(find.text('dart.dev'), findsOneWidget, reason: 'sin www.');
      await tester.tap(find.text('dart.dev'));
      expect(opened?.title, 'Dart');
    });

    testWidgets('mientras busca muestra el paso en curso', (tester) async {
      await tester.pumpWidget(host(AssistantMessageView(
          text: '',
          colors: _colors,
          isStreaming: true,
          status: 'Buscando en internet…')));
      expect(find.text('Buscando en internet…'), findsOneWidget);
    });

    testWidgets('el modelo de razonamiento muestra "Razonando…"',
        (tester) async {
      await tester.pumpWidget(host(AssistantMessageView(
          text: '', colors: _colors, isStreaming: true, isThinking: true)));
      expect(find.text('Razonando…'), findsOneWidget);
    });

    testWidgets('avisa si no se pudo buscar y ofrece instalar el especialista',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(host(AssistantMessageView(
        text: 'Respuesta',
        colors: _colors,
        webError: 'Sin conexión a internet.',
        suggestion: 'Para código, instala Qwen 2.5 Coder 1.5B',
        onSuggestionTap: () => tapped = true,
      )));
      expect(
          find.textContaining(
              'No pude buscar en internet. Sin conexión a internet.'),
          findsOneWidget);
      await tester.tap(find.textContaining('instala Qwen 2.5 Coder'));
      expect(tapped, isTrue);
    });
  });

  group('ChatComposer', () {
    Widget composer(
        {WebSearchMode mode = WebSearchMode.auto,
        AgentRole? role,
        VoidCallback? onWeb,
        VoidCallback? onRole,
        bool generating = false}) {
      return host(ChatComposer(
        controller: TextEditingController(),
        colors: _colors,
        isGenerating: generating,
        isListening: false,
        onSend: () {},
        onStop: () {},
        onMic: () {},
        onAttach: () {},
        webMode: mode,
        onWebTap: onWeb,
        forcedRole: role,
        onRoleTap: onRole,
      ));
    }

    testWidgets('muestra el modo de internet y la especialidad',
        (tester) async {
      await tester.pumpWidget(
          composer(mode: WebSearchMode.always, role: AgentRole.reasoning));
      expect(find.text('Web'), findsOneWidget);
      expect(find.text('Razonamiento'), findsOneWidget);
    });

    testWidgets('automático: "Auto" en ambos chips', (tester) async {
      await tester.pumpWidget(composer());
      expect(find.text('Auto'), findsNWidgets(2));
    });

    testWidgets('internet apagado no muestra etiqueta', (tester) async {
      await tester.pumpWidget(composer(mode: WebSearchMode.off));
      expect(find.text('Web'), findsNothing);
      expect(find.byIcon(HubIcons.public_off_rounded), findsOneWidget);
    });

    testWidgets('los chips responden al toque', (tester) async {
      var web = 0, roles = 0;
      await tester
          .pumpWidget(composer(onWeb: () => web++, onRole: () => roles++));
      await tester.tap(find.byIcon(HubIcons.language_rounded));
      await tester.tap(find.byIcon(HubIcons.auto_awesome_rounded));
      expect([web, roles], [1, 1]);
    });

    testWidgets('mientras Vantablack Hub responde los chips se desactivan',
        (tester) async {
      var web = 0;
      await tester.pumpWidget(composer(onWeb: () => web++, generating: true));
      await tester.tap(find.byIcon(HubIcons.language_rounded));
      expect(web, 0);
    });

    testWidgets('no se desborda en una pantalla angosta', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
          composer(mode: WebSearchMode.always, role: AgentRole.reasoning));
      expect(tester.takeException(), isNull);
    });
  });

  group('Hojas', () {
    testWidgets(
        'el selector de especialidad devuelve la elegida (y Auto = null)',
        (tester) async {
      AgentRole? chosen = AgentRole.general;
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showRolePicker(context, _theme, null, (r) {
                chosen = r;
                calls++;
              }),
              child: const Text('abrir'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Código'));
      await tester.pumpAndSettle();
      expect(chosen, AgentRole.code);

      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Automático'));
      await tester.pumpAndSettle();
      expect(chosen, isNull);
      expect(calls, 2);
    });

    testWidgets(
        'el panel del orquestador cambia el modo de internet y lo guarda',
        (tester) async {
      await OrchestratorSettings.instance.init();
      final models = ModelCatalog.build();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: OrchestratorSheet(
                theme: _theme,
                models: models,
                totalRamGb: 8,
                onDownload: (_) {})),
      ));
      await tester.tap(find.text('Siempre'));
      await tester.pumpAndSettle();
      expect(OrchestratorSettings.instance.webSearch, WebSearchMode.always);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(OrchestratorSettings.keyWebMode), 'always');
      await OrchestratorSettings.instance.setWebSearch(WebSearchMode.auto);
    });

    testWidgets(
        'si hay un especialista ligero instalado ofrece "Mejorar" en vez de "Descargar"',
        (tester) async {
      final models = ModelCatalog.build();
      models.firstWhere((m) => m.id == ModelCatalog.coderSmall).isDownloaded =
          true;
      var downloaded = '';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: OrchestratorSheet(
                theme: _theme,
                models: models,
                totalRamGb: 8,
                onDownload: (m) => downloaded = m.id)),
      ));
      expect(find.textContaining('Usa Qwen 2.5 Coder 0.5B'), findsOneWidget);
      await tester.tap(find.text('Mejorar'));
      expect(downloaded, ModelCatalog.coder);
    });

    testWidgets('el modo de internet cicla Apagada → Automática → Siempre',
        (tester) async {
      final s = OrchestratorSettings.instance;
      await s.setWebSearch(WebSearchMode.off);
      await s.cycleWebSearch();
      expect(s.webSearch, WebSearchMode.auto);
      await s.cycleWebSearch();
      expect(s.webSearch, WebSearchMode.always);
      await s.cycleWebSearch();
      expect(s.webSearch, WebSearchMode.off);
      await s.setWebSearch(WebSearchMode.auto);
    });
  });
}
