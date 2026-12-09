import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/character.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/providers/settings_provider.dart';
import 'package:dart_rpg/screens/game_screen.dart';
import '../mocks/shared_preferences_mock.dart';
import '../mocks/mock_game_provider.dart';
import '../mocks/mock_datasworn_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockGameProvider gameProvider;
  late MockDataswornProvider dataswornProvider;
  late SettingsProvider settingsProvider;
  late Game testGame;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = MockGameProvider();
    dataswornProvider = MockDataswornProvider();
    settingsProvider = SettingsProvider();

    testGame = Game(name: 'Neon Run');
    final char = Character.createMainCharacter('Runner');
    testGame.addCharacter(char);
    gameProvider.setCurrentGameForTest(testGame);
  });

  Widget buildApp({int initialTabIndex = 1}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(value: dataswornProvider),
        ChangeNotifierProvider<SettingsProvider>.value(value: settingsProvider),
      ],
      child: MaterialApp(
        home: GameScreen(gameId: testGame.id, initialTabIndex: initialTabIndex),
      ),
    );
  }

  group('Game Screen Navigation', () {
    testWidgets('uses a bottom NavigationBar on phones', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
    });

    testWidgets('uses a NavigationRail on wide screens', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      await tester.tap(find.text('Journal'));
      await tester.pumpAndSettle();
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(rail.selectedIndex, 0);
    });

    testWidgets('rail fits short landscape windows without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(900, 320);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('crossing the breakpoint keeps the active tab state',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildApp(initialTabIndex: 3));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(Tab, 'Completed'));
      await tester.pumpAndSettle();
      TabController controller() =>
          tester.widget<TabBar>(find.byType(TabBar)).controller!;
      final before = controller().index;
      expect(before, isNot(0));

      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(controller().index, before);
    });

    testWidgets('displays game name in app bar', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Neon Run'), findsOneWidget);
    });

    testWidgets('shows all bottom navigation tabs', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.text('Journal'), findsOneWidget);
      expect(find.text('Characters'), findsOneWidget);
      expect(find.text('Locations'), findsOneWidget);
      expect(find.text('Quests'), findsOneWidget);
      expect(find.text('Reference'), findsOneWidget);
    });

    testWidgets('starts on Characters tab by default', (tester) async {
      // Use a game without a main character so it stays on Characters tab
      final noCharGame = Game(name: 'Empty');
      gameProvider.setCurrentGameForTest(noCharGame);

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
          ChangeNotifierProvider<DataswornProvider>.value(value: dataswornProvider),
          ChangeNotifierProvider<SettingsProvider>.value(value: settingsProvider),
        ],
        child: MaterialApp(
          home: GameScreen(gameId: noCharGame.id),
        ),
      ));
      await tester.pumpAndSettle();

      // Characters tab content should be visible
      expect(find.text('No characters yet'), findsOneWidget);
    });

    testWidgets('can navigate to Journal tab', (tester) async {
      await tester.pumpWidget(buildApp(initialTabIndex: 1));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Journal'));
      await tester.pumpAndSettle();

      // Journal content should be visible (no session selected)
      expect(find.textContaining('session'), findsWidgets);
    });

    testWidgets('can navigate to Locations tab', (tester) async {
      // Use a game with no main character to stay on Characters initially
      final noCharGame = Game(name: 'Empty');
      gameProvider.setCurrentGameForTest(noCharGame);

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
          ChangeNotifierProvider<DataswornProvider>.value(value: dataswornProvider),
          ChangeNotifierProvider<SettingsProvider>.value(value: settingsProvider),
        ],
        child: MaterialApp(
          home: GameScreen(gameId: noCharGame.id, initialTabIndex: 1),
        ),
      ));
      await tester.pumpAndSettle();

      // Verify we start on Characters tab
      expect(find.text('No characters yet'), findsOneWidget);

      await tester.tap(find.text('Locations'));
      // Graph view animates continuously, so use pump instead of pumpAndSettle
      await tester.pump(const Duration(milliseconds: 500));

      // Characters empty state should no longer be visible
      expect(find.text('No characters yet'), findsNothing);
    });

    testWidgets('respects initialTabIndex parameter', (tester) async {
      await tester.pumpWidget(buildApp(initialTabIndex: 4));
      await tester.pumpAndSettle();

      // Should start on Reference tab with Moves/Oracles/Assets sub-tabs
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
      // Sub-tabs should be visible
      expect(find.text('Moves'), findsOneWidget);
      expect(find.text('Oracles'), findsOneWidget);
      expect(find.text('Assets'), findsOneWidget);
    });

    testWidgets('shows settings popup menu', (tester) async {
      // Use a game without main character to avoid Journal tab with animations
      final simpleGame = Game(name: 'Simple');
      gameProvider.setCurrentGameForTest(simpleGame);

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
          ChangeNotifierProvider<DataswornProvider>.value(value: dataswornProvider),
          ChangeNotifierProvider<SettingsProvider>.value(value: settingsProvider),
        ],
        child: MaterialApp(
          home: GameScreen(gameId: simpleGame.id, initialTabIndex: 1),
        ),
      ));
      await tester.pumpAndSettle();

      // Tap the settings popup menu button
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      expect(find.text('Game Settings'), findsOneWidget);
      expect(find.text('App Settings'), findsOneWidget);
    });

    testWidgets('shows export button in app bar', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.save_alt), findsOneWidget);
    });
  });
}
