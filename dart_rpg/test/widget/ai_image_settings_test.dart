import 'dart:io';

import 'package:dart_rpg/models/ai_config.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/providers/ai_config_provider.dart';
import 'package:dart_rpg/providers/ai_image_provider.dart';
import 'package:dart_rpg/widgets/ai_image_generation_settings_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../mocks/mock_game_provider.dart';

void main() {
  final fixture =
      File('test/fixtures/openrouter_image_models.json').readAsStringSync();

  late MockGameProvider gameProvider;
  late AiConfigProvider aiConfigProvider;
  late Game game;

  setUp(() {
    game = Game(name: 'Test');
    gameProvider = MockGameProvider()..setCurrentGameForTest(game);
    aiConfigProvider = AiConfigProvider(gameProvider);
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    final client = MockClient((request) async => http.Response(fixture, 200));
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AiConfigProvider>.value(value: aiConfigProvider),
          ChangeNotifierProvider(create: (_) => AiImageProvider(client: client)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AiImageGenerationSettingsWidget(
                game: game,
                aiConfigProvider: aiConfigProvider,
                initiallyExpanded: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an old provider is explained and OpenRouter can replace it',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    game.aiConfig = AiConfig.fromJson({
      'aiImageGenerationEnabled': true,
      'aiImageProvider': 'stability',
    });
    await pumpSettings(tester);

    expect(find.textContaining('Stability AI is no longer supported'),
        findsOneWidget);
    expect(find.text('Needs setup'), findsOneWidget);

    await tester.tap(find.text('OpenRouter'));
    await tester.pumpAndSettle();

    expect(game.aiConfig.aiImageProvider, AiConfig.openRouterProvider);
    expect(find.textContaining('no longer supported'), findsNothing);
    // The live list loaded and the default model is preselected.
    expect(find.textContaining('Nano Banana 2'), findsOneWidget);
    expect(find.text('Sign in with OpenRouter'), findsOneWidget);

    await tester.enterText(
        find.widgetWithText(TextField, 'OpenRouter API key'), 'sk-or-test');
    await tester.tap(find.text('Save key'));
    await tester.pumpAndSettle();

    expect(game.aiConfig.imageApiKey, 'sk-or-test');
    expect(find.text('Connected to OpenRouter'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
  });

  testWidgets('a custom endpoint is ready once it has a URL and model',
      (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    game.aiConfig.aiImageGenerationEnabled = true;
    await pumpSettings(tester);

    await tester.tap(find.text('Custom endpoint'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Endpoint URL'),
        'http://localhost:8080/v1');
    await tester.enterText(find.widgetWithText(TextField, 'Model'), 'sdxl');
    await tester.pumpAndSettle();

    expect(game.aiConfig.customImageEndpoint, 'http://localhost:8080/v1');
    expect(game.aiConfig.imageModel, 'sdxl');
    expect(find.text('Ready'), findsOneWidget);
  });
}
