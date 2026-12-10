import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dart_rpg/providers/settings_provider.dart';
import '../mocks/shared_preferences_mock.dart';
import 'package:dart_rpg/models/quest.dart';
import 'package:dart_rpg/widgets/common/ranked_progress_panel.dart';
import 'package:dart_rpg/widgets/progress_track_widget.dart';

void main() {
  setUp(setupSharedPreferencesMock);

  Widget host(Widget child) => ChangeNotifierProvider<SettingsProvider>(
        create: (_) => SettingsProvider(),
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );

  testWidgets('tapping the track reports one more tick, keeping partial boxes',
      (tester) async {
    int? reported;
    await tester.pumpWidget(host(RankedProgressPanel(
      rank: QuestRank.dangerous,
      progressTicks: 5, // 1 box + 1 tick
      rollLabel: 'Progress Roll',
      onTicksChanged: (t) => reported = t,
    )));
    await tester.tap(find.byType(ProgressTrackWidget));
    await tester.pump();

    expect(reported, 6);
    expect(find.text('Progress: 1/10'), findsOneWidget);
  });

  testWidgets('hides buttons and ignores taps when not editable',
      (tester) async {
    int? reported;
    await tester.pumpWidget(host(RankedProgressPanel(
      rank: QuestRank.epic,
      progressTicks: 8,
      rollLabel: 'Forge a Bond',
      isEditable: false,
      onTicksChanged: (t) => reported = t,
    )));
    await tester.tap(find.byType(ProgressTrackWidget), warnIfMissed: false);
    await tester.pump();

    expect(reported, isNull);
    expect(find.byIcon(Icons.casino), findsNothing);
  });

  testWidgets('shows the custom roll label on wide screens', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(RankedProgressPanel(
      rank: QuestRank.formidable,
      progressTicks: 0,
      rollLabel: 'Infiltrate Segment',
      onProgressRoll: () {},
    )));
    expect(find.text('Infiltrate Segment'), findsOneWidget);
    expect(find.text('Each advance adds 1 box (4 ticks) based on rank'),
        findsOneWidget);
  });
}
