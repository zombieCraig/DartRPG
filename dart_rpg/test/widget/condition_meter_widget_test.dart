import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:dart_rpg/models/character.dart';
import 'package:dart_rpg/providers/settings_provider.dart';
import 'package:dart_rpg/widgets/condition_meter_widget.dart';
import 'package:dart_rpg/widgets/progress_track_widget.dart';
import '../mocks/shared_preferences_mock.dart';

void main() {
  setUp(setupSharedPreferencesMock);

  // A condition meter counts whole boxes; screen readers must not describe
  // it as ticks (which would read "0 boxes" for a filled meter).
  testWidgets('condition meter semantics describe whole boxes',
      (tester) async {
    final handle = tester.ensureSemantics();
    int? changed;
    await tester.pumpWidget(ChangeNotifierProvider<SettingsProvider>(
      create: (_) => SettingsProvider(),
      child: MaterialApp(
        home: Scaffold(
          body: ConditionMeterWidget(
            control: AssetControl(
                label: 'Integrity', max: 5, value: 3, fieldType: 'condition_meter'),
            isEditable: true,
            onValueChanged: (v) => changed = v,
          ),
        ),
      ),
    ));

    final node = tester.getSemantics(find.byType(ProgressTrackWidget));
    expect(node.value, '3 of 5 boxes');
    expect(node.increasedValue, '4 of 5 boxes');

    await tester.tap(find.byType(ProgressTrackWidget));
    expect(changed, 4);
    handle.dispose();
  });
}
