import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dart_rpg/models/character.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/move.dart';
import 'package:dart_rpg/models/journal_entry.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/widgets/character/dialogs/character_edit_dialog.dart';
import 'package:dart_rpg/widgets/moves/roll_result_view.dart';
import '../mocks/shared_preferences_mock.dart';
import '../mocks/mock_game_provider.dart';
import '../mocks/mock_datasworn_provider.dart';

// The compact stats panel picks its layout with a LayoutBuilder, which can't
// report intrinsic sizes. AlertDialog measures its content intrinsically, so
// the dialogs hosting the panel must give it a definite width.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockGameProvider gameProvider;
  late Character character;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = MockGameProvider();
    final game = Game(name: 'Test');
    character = Character.createMainCharacter('Runner');
    game.addCharacter(character);
    gameProvider.setCurrentGameForTest(game);
  });

  Widget host(Widget child) => MultiProvider(
        providers: [
          ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
          ChangeNotifierProvider<DataswornProvider>.value(
              value: MockDataswornProvider()),
        ],
        child: MaterialApp(home: Scaffold(body: child)),
      );

  for (final size in const [Size(400, 800), Size(1280, 800)]) {
    testWidgets('CharacterEditDialog lays out stats at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(host(CharacterEditDialog(
        gameProvider: gameProvider,
        character: character,
      )));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('MOMENTUM'), findsOneWidget);
    });

    testWidgets('RollResultView Adjust Stats lays out at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final move = Move(id: 'm', name: 'Face Danger', rollType: 'action_roll');
      await tester.pumpWidget(host(RollResultView(
        move: move,
        moveRoll: MoveRoll(
          moveName: 'Face Danger',
          rollType: 'action_roll',
          outcome: 'weak hit',
          actionDie: 4,
          challengeDice: const [3, 6],
          stat: 'Edge',
          statValue: 2,
        ),
        rollResult: const {
          'outcome': 'weak hit',
          'actionDie': 4,
          'challengeDice': [3, 6],
          'actionValue': 6,
        },
        character: character,
        onClose: () {},
        onRollAgain: () {},
      )));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'before Adjust Stats');
      await tester.tap(find.text('Adjust Stats'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('MOMENTUM'), findsOneWidget);
    });
  }
}
