import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/journal_entry.dart';
import 'package:dart_rpg/models/session.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/providers/settings_provider.dart';
import 'package:dart_rpg/screens/journal_entry_screen.dart';
import 'package:dart_rpg/utils/datasworn_link_parser.dart';
import 'package:dart_rpg/widgets/journal/journal_insert_target.dart';
import '../mocks/mock_game_provider.dart';
import '../mocks/shared_preferences_mock.dart';

class _RecordingGameProvider extends MockGameProvider {
  @override
  Future<JournalEntry> createJournalEntry(String content) async =>
      currentSession!.createNewEntry(content);

  @override
  Future<void> persistAndNotify() async {}
}

// A move link in a roll result (e.g. "Pay the Price" on a miss) opens a
// detail dialog on the root navigator. Its oracle "Add to Journal" must land
// in the entry being edited, not in a separate new entry.
void main() {
  late _RecordingGameProvider gameProvider;
  late Session session;
  late DataswornProvider datasworn;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = _RecordingGameProvider();
    final game = Game(id: 'g', name: 'Test');
    session = Session(id: 's', title: 'S', gameId: game.id);
    gameProvider.setCurrentGameForTest(game);
    gameProvider.setCurrentSessionForTest(session);
  });

  Future<void> pumpApp(WidgetTester tester, Widget home) async {
    datasworn = DataswornProvider();
    await tester.runAsync(
        () => datasworn.loadDatasworn('assets/data/fe_runners.json'));
    await tester.binding.setSurfaceSize(const Size(1000, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(value: datasworn),
        ChangeNotifierProvider<SettingsProvider>(
            create: (_) => SettingsProvider()),
      ],
      child: MaterialApp(home: home),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> rollPayThePriceFromLink(
      WidgetTester tester, BuildContext context) async {
    DataswornLinkParser.handleMarkdownLink(context, datasworn, 'Pay the Price',
        'datasworn:move:fe_runners/fate/pay_the_price', null);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Select Oracle'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownMenuItem<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Roll on Oracle'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add to Journal'));
    await tester.tap(find.text('Add to Journal'));
    await tester.pumpAndSettle();
  }

  testWidgets('adds the oracle roll to the entry being edited',
      (tester) async {
    await pumpApp(tester, const JournalEntryScreen());
    await tester.enterText(find.byType(TextField).first, 'Ran the job. ');
    await tester.pump();

    await rollPayThePriceFromLink(
        tester, tester.element(find.byType(JournalEntryScreen)));

    final editor = tester.widget<TextField>(find.byType(TextField).first);
    expect(editor.controller!.text, startsWith('Ran the job. '));
    expect(editor.controller!.text.length, greaterThan('Ran the job. '.length));
    // Nothing went to a separate entry.
    expect(session.entries, isEmpty);
  });

  testWidgets('with no entry being edited, saves the roll as a new entry',
      (tester) async {
    await pumpApp(tester, const Scaffold(body: Text('home')));
    expect(JournalInsertTarget.current, isNull);

    await rollPayThePriceFromLink(tester, tester.element(find.text('home')));

    expect(session.entries, hasLength(1));
    expect(session.entries.single.oracleRolls, hasLength(1));
  });
}
