import 'package:dart_rpg/models/faction.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/widgets/factions/faction_oracle_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DataswornProvider datasworn;

  setUpAll(() async {
    datasworn = DataswornProvider();
    await datasworn.loadDatasworn('assets/data/fe_runners.json');
  });

  void expectPlainName(String? name) {
    expect(name, isNotNull);
    expect(name, isNotEmpty);
    expect(name, isNot(contains('datasworn:')));
    expect(name, isNot(contains('[')));
    expect(name, isNot(contains('+')));
    expect(name!.toLowerCase(), isNot(contains('replace vowels')));
    expect(name.toLowerCase(), isNot(contains('suffix')));
  }

  test('every underground name template resolves to a plain name', () async {
    const templates = [
      '[Descriptor](datasworn:oracle_rollable:fe_runners/core/descriptor) + [Political Group Name](datasworn:oracle_rollable:fe_runners/faction/political_name) Suffix',
      '[Action](datasworn:oracle_rollable:starforged/core/action) (Replace vowels with numbers)',
      '[Theme](datasworn:oracle_rollable:fe_runners/core/theme) + [Focus](datasworn:oracle_rollable:fe_runners/core/focus)',
      '[Theme](datasworn:oracle_rollable:fe_runners/core/theme) + Squad',
      'Ghost + [Theme](datasworn:oracle_rollable:fe_runners/core/theme)',
    ];
    for (final template in templates) {
      for (var i = 0; i < 20; i++) {
        final name =
            await FactionOracleHelper.resolveNameTemplate(template, datasworn);
        expectPlainName(name);
      }
    }
  });

  test('fixed words in a template are kept', () async {
    final squad = await FactionOracleHelper.resolveNameTemplate(
        '[Theme](datasworn:oracle_rollable:fe_runners/core/theme) + Squad',
        datasworn);
    expect(squad, endsWith(' Squad'));
    final ghost = await FactionOracleHelper.resolveNameTemplate(
        'Ghost + [Theme](datasworn:oracle_rollable:fe_runners/core/theme)',
        datasworn);
    expect(ghost, startsWith('Ghost '));
  });

  test('political suffix row uses only the second column', () async {
    const suffixes = {
      'Vanguard', 'Alliance', 'Party', 'Front', 'Movement', 'Future',
      'Initiative', 'Coalition', 'Collective', 'Network', 'Guild', 'League',
      'Pact', 'Treaty', 'Bloc', 'Federation', 'Consortium', 'Syndicate',
      'Society', 'Brotherhood',
    };
    for (var i = 0; i < 20; i++) {
      final name = await FactionOracleHelper.resolveNameTemplate(
          '[Descriptor](datasworn:oracle_rollable:fe_runners/core/descriptor) + [Political Group Name](datasworn:oracle_rollable:fe_runners/faction/political_name) Suffix',
          datasworn);
      expect(suffixes.any(name.endsWith), isTrue, reason: name);
    }
  });

  test('rolled underground names never contain raw links', () async {
    for (var i = 0; i < 100; i++) {
      expectPlainName(
          await FactionOracleHelper.rollName(FactionType.underground, datasworn));
    }
  });

  test('vowelsToNumbers', () {
    expect(FactionOracleHelper.vowelsToNumbers('Infiltrate'), '1nf1ltr4t3');
    expect(FactionOracleHelper.vowelsToNumbers('Corrupt'), 'C0rrupt');
  });
}
