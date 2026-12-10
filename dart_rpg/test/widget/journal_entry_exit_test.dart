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
import '../mocks/mock_datasworn_provider.dart';
import '../mocks/mock_game_provider.dart';
import '../mocks/shared_preferences_mock.dart';

class _RecordingGameProvider extends MockGameProvider {
  @override
  Future<JournalEntry> createJournalEntry(String content) async =>
      currentSession!.createNewEntry(content);
}

void main() {
  late _RecordingGameProvider gameProvider;
  late Session session;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = _RecordingGameProvider();
    final game = Game(id: 'g', name: 'Test');
    session = Session(id: 's', title: 'S', gameId: game.id);
    gameProvider.setCurrentGameForTest(game);
    gameProvider.setCurrentSessionForTest(session);
  });

  Future<void> openEditor(WidgetTester tester) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(
            value: MockDataswornProvider()),
        ChangeNotifierProvider<SettingsProvider>(
            create: (_) => SettingsProvider()),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const JournalEntryScreen())),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Ran the job.');
    await tester.pump();
  }

  testWidgets('editing does not block back navigation (iOS back-swipe)',
      (tester) async {
    await openEditor(tester);

    final route =
        ModalRoute.of(tester.element(find.byType(JournalEntryScreen)))!;
    // CupertinoPageRoute disables its back-swipe for doNotPop.
    expect(route.popDisposition, isNot(RoutePopDisposition.doNotPop));
  });

  testWidgets('a pop that bypasses the back button still saves the entry',
      (tester) async {
    await openEditor(tester);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    expect(find.byType(JournalEntryScreen), findsNothing);
    expect(session.entries.map((e) => e.content), contains('Ran the job.'));
  });
}
