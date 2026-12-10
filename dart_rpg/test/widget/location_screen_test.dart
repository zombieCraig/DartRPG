import 'package:dart_rpg/models/location.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/screens/location_screen.dart';
import 'package:dart_rpg/widgets/locations/location_details_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mocks/mock_datasworn_provider.dart';

void main() {
  late GameProvider gameProvider;
  late Location alpha; // Core
  late Location bravo; // CorpNet: can connect to Core
  late Location dark; // DarkNet: can't connect to Core

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    gameProvider = GameProvider();
    await gameProvider.createGame('Test Game');
    alpha = await gameProvider.createLocation('Alpha', x: 0, y: 0);
    bravo = await gameProvider.createLocation('Bravo',
        segment: LocationSegment.corpNet, x: 200, y: 0);
    dark = await gameProvider.createLocation('Dark',
        segment: LocationSegment.darkNet, x: -200, y: 150);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(
            value: MockDataswornProvider()),
      ],
      child: MaterialApp(
        home: LocationScreen(gameId: gameProvider.currentGame!.id),
      ),
    ));
    await tester.pump();
    await tester.pump();
  }

  /// Unmounts the screen and lets snack bar and gesture timers run out.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  TransformationController view(WidgetTester tester) => tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!;

  bool isDimmed(WidgetTester tester, String initials) => tester
      .widgetList<Opacity>(
          find.ancestor(of: find.text(initials), matching: find.byType(Opacity)))
      .any((o) => o.opacity < 1);

  Finder inPanel(String text) => find.descendant(
      of: find.byType(LocationDetailsPanel), matching: find.text(text));

  testWidgets('tapping a location shows its details without moving the map',
      (tester) async {
    await pumpScreen(tester);
    final before = view(tester).value.clone();

    await tester.tap(find.text('Al'));
    await tester.pump();

    expect(inPanel('Alpha'), findsOneWidget);
    expect(view(tester).value, equals(before));

    // Tapping empty map closes the panel.
    await tester.tapAt(const Offset(20, 300));
    await tester.pump();
    expect(find.byType(LocationDetailsPanel), findsNothing);

    await finish(tester);
  });

  testWidgets('a quick second tap opens the editor', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Al'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Al'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // dialog opens

    expect(find.text('Edit Location'), findsOneWidget);

    await finish(tester);
  });

  testWidgets('long-press then tap connects, and Undo disconnects',
      (tester) async {
    await pumpScreen(tester);

    await tester.longPress(find.text('Al'));
    await tester.pump();
    expect(find.text('Tap a location to connect to Alpha'), findsOneWidget);
    expect(isDimmed(tester, 'Da'), isTrue, reason: 'DarkNet is not adjacent');
    expect(isDimmed(tester, 'Br'), isFalse);

    await tester.tap(find.text('Br'));
    await tester.pump();
    expect(alpha.isConnectedTo(bravo.id), isTrue);
    expect(bravo.isConnectedTo(alpha.id), isTrue);
    expect(find.text('Tap a location to connect to Alpha'), findsNothing);
    expect(inPanel('Bravo'), findsOneWidget, reason: 'shown as a connection');

    await tester.pump(const Duration(seconds: 1)); // snack bar slides in
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(alpha.isConnectedTo(bravo.id), isFalse);

    await finish(tester);
  });

  testWidgets('connecting across non-adjacent segments is refused',
      (tester) async {
    await pumpScreen(tester);

    await tester.longPress(find.text('Al'));
    await tester.pump();
    await tester.tap(find.text('Da'));
    await tester.pump();

    expect(alpha.isConnectedTo(dark.id), isFalse);
    expect(find.textContaining("Core can't connect to DarkNet"), findsOneWidget);
    // Still picking a target.
    expect(find.text('Tap a location to connect to Alpha'), findsOneWidget);

    await finish(tester);
  });

  testWidgets('a connection can be removed from the details panel',
      (tester) async {
    await gameProvider.connectLocations(alpha.id, bravo.id);
    await pumpScreen(tester);

    await tester.tap(find.text('Al'));
    await tester.pump();
    await tester.tap(find.byTooltip('Disconnect'));
    await tester.pump();

    expect(alpha.isConnectedTo(bravo.id), isFalse);
    expect(find.text('Disconnected Alpha and Bravo'), findsOneWidget);

    await finish(tester);
  });

  testWidgets('names show under nodes and hide when zoomed far out',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text('Bravo'), findsOneWidget);

    view(tester).value = Matrix4.diagonal3Values(0.3, 0.3, 0.3);
    await tester.pump();
    expect(find.text('Bravo'), findsNothing);
    expect(find.text('Br'), findsOneWidget, reason: 'nodes stay');

    await finish(tester);
  });

  testWidgets('search fades the locations that do not match', (tester) async {
    await pumpScreen(tester);

    await tester.enterText(find.byType(TextField), 'brav');
    await tester.pump();

    expect(isDimmed(tester, 'Al'), isTrue);
    expect(isDimmed(tester, 'Br'), isFalse);
    // A single match is selected.
    expect(inPanel('Bravo'), findsOneWidget);

    await finish(tester);
  });
}
