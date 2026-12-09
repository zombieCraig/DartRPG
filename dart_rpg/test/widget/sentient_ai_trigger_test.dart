import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/providers/ai_config_provider.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/widgets/sentient_ai_dialog.dart';
import '../mocks/shared_preferences_mock.dart';
import '../mocks/mock_game_provider.dart';
import '../mocks/mock_datasworn_provider.dart';

void main() {
  late MockGameProvider gameProvider;
  late Game game;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = MockGameProvider();
    game = Game(name: 'Test');
    gameProvider.setCurrentGameForTest(game);
  });

  Future<void> trigger(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(
            value: MockDataswornProvider()),
        ChangeNotifierProvider<AiConfigProvider>(
            create: (_) => AiConfigProvider(gameProvider)),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  SentientAiDialog.handleTrigger(context, onOutcome: (_) {}),
              child: const Text('roll'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('roll'));
    await tester.pumpAndSettle();
  }

  testWidgets('does nothing when the Sentient AI is turned off',
      (tester) async {
    game.aiConfig.sentientAiEnabled = false;
    await trigger(tester);
    expect(find.byType(SentientAiDialog), findsNothing);
  });

  testWidgets('shows the dialog with the configured AI name', (tester) async {
    game.aiConfig.sentientAiEnabled = true;
    game.aiConfig.sentientAiName = 'GHOST';
    await trigger(tester);
    expect(find.byType(SentientAiDialog), findsOneWidget);
    expect(find.text('GHOST has appeared!'), findsOneWidget);
  });
}
