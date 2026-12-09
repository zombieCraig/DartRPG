import 'dart:async';
import 'dart:convert';

import 'package:dart_rpg/models/clock.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/game_migrations.dart';
import 'package:dart_rpg/models/quest.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/services/api_key_store.dart';
import 'package:dart_rpg/utils/file_export.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// In-memory prefs store that fails writes to one key, to simulate storage
/// filling up part-way through an import. Platforms report failure either by
/// throwing or by returning false.
class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore(this.failKey, {required this.throws}) : super.empty();
  final String failKey;
  final bool throws;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.$failKey') {
      if (throws) throw Exception('QuotaExceededError');
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}

/// A legacy (v0) save: no schemaVersion and API keys embedded in the game.
Map<String, dynamic> legacyGameJson({String id = 'legacy-1'}) {
  final json = Game(name: 'Legacy', id: id).toJson()
    ..remove('schemaVersion')
    ..['aiApiKeys'] = {'openai': 'sk-legacy'};
  return jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Save format', () {
    test('toJson writes schemaVersion and never API keys', () {
      final game = Game(name: 'Test', aiApiKeys: {'openai': 'sk-secret'});
      final json = game.toJson();

      expect(json['schemaVersion'], GameMigrations.currentSchemaVersion);
      expect(json.containsKey('aiApiKeys'), isFalse);
      expect(game.toJsonString(), isNot(contains('sk-secret')));
    });

    test('legacy save loads, keeps keys in memory, drops them on save', () {
      final game = Game.fromJson(legacyGameJson());

      expect(game.aiConfig.aiApiKeys, {'openai': 'sk-legacy'});
      expect(game.toJsonString(), isNot(contains('sk-legacy')));
    });

    test('save from a newer app version is refused', () {
      final json = Game(name: 'Future').toJson()..['schemaVersion'] = 999;
      expect(
        () => Game.fromJson(json),
        throwsA(isA<UnsupportedSaveVersionException>()),
      );
    });

    test('migrate does not mutate its input', () {
      final json = legacyGameJson();
      GameMigrations.migrate(json);
      expect(json.containsKey('aiApiKeys'), isTrue);
      expect(json.containsKey('schemaVersion'), isFalse);
    });
  });

  group('sanitizeFileName', () {
    test('strips invalid characters and spaces', () {
      expect(sanitizeFileName('My: Game/<1>?.json'), 'My_Game1.json');
      expect(sanitizeFileName('  '), 'export');
    });
  });

  group('GameProvider import', () {
    late GameProvider provider;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      provider = GameProvider();
      await Future<void>.delayed(Duration.zero);
    });

    test('imports a single game export', () async {
      final source = Game(name: 'Run', id: 'g1')
        ..quests
            .add(Quest(title: 'Q', characterId: 'c', rank: QuestRank.dangerous))
        ..clocks
            .add(Clock(title: 'Heat', segments: 4, type: ClockType.tension));

      final imported =
          await provider.importFromJsonString(source.toJsonString());

      expect(imported!.id, 'g1');
      expect(imported.quests, hasLength(1));
      expect(imported.clocks, hasLength(1));
      expect(provider.gameSummaries.map((s) => s.id), contains('g1'));
    });

    test('ID collision keeps all data under a new ID', () async {
      final source = Game(name: 'Run', id: 'g1')
        ..quests
            .add(Quest(title: 'Q', characterId: 'c', rank: QuestRank.dangerous))
        ..clocks.add(Clock(title: 'Heat', segments: 4, type: ClockType.tension))
        ..selectedTruths['t'] = 'a';
      await provider.importFromJsonString(source.toJsonString());

      final copy = await provider.importFromJsonString(source.toJsonString());

      expect(copy!.id, isNot('g1'));
      expect(copy.name, 'Run (Imported)');
      expect(copy.quests, hasLength(1));
      expect(copy.clocks, hasLength(1));
      expect(copy.selectedTruths['t'], 'a');
      expect(provider.gameSummaries, hasLength(2));
    });

    test('restores a full backup', () async {
      final backup = jsonEncode({
        'format': GameProvider.backupFormat,
        'formatVersion': GameProvider.backupFormatVersion,
        'games': [
          Game(name: 'A', id: 'a').toJson(),
          Game(name: 'B', id: 'b').toJson(),
        ],
      });

      final current = await provider.importFromJsonString(backup);

      expect(current!.id, 'a');
      expect(provider.gameSummaries.map((s) => s.id), containsAll(['a', 'b']));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_b'), isNotNull);
    });

    test('rejects files that are not games or backups', () async {
      expect(
        () => provider.importFromJsonString('{"hello": "world"}'),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => provider.importFromJsonString('[1, 2]'),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects a backup with a malformed entry and imports nothing',
        () async {
      final backup = jsonEncode({
        'format': GameProvider.backupFormat,
        'formatVersion': GameProvider.backupFormatVersion,
        'games': [Game(name: 'A', id: 'a').toJson(), null],
      });

      await expectLater(
        provider.importFromJsonString(backup),
        throwsA(isA<FormatException>()),
      );
      expect(provider.gameSummaries, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_a'), isNull);
    });

    for (final throws in [true, false]) {
      test(
          'a write failure part-way through rolls back the whole import '
          '(${throws ? 'throws' : 'returns false'})', () async {
        final original = SharedPreferencesStorePlatform.instance;
        addTearDown(() {
          SharedPreferencesStorePlatform.instance = original;
          SharedPreferences.resetStatic();
        });
        SharedPreferencesStorePlatform.instance =
            _FailingStore('game_b', throws: throws);
        SharedPreferences.resetStatic();

        final backup = jsonEncode({
          'format': GameProvider.backupFormat,
          'formatVersion': GameProvider.backupFormatVersion,
          'games': [
            Game(name: 'A', id: 'a').toJson(),
            Game(name: 'B', id: 'b').toJson(),
          ],
        });

        await expectLater(
            provider.importFromJsonString(backup), throwsException);
        expect(provider.gameSummaries, isEmpty);
        expect(provider.currentGame, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('game_a'), isNull);
      });
    }

    test('backup of legacy games keeps every game\'s API keys', () async {
      final a = legacyGameJson(id: 'a')..['aiApiKeys'] = {'openai': 'sk-a'};
      final b = legacyGameJson(id: 'b')..['aiApiKeys'] = {'anthropic': 'sk-b'};
      final backup = jsonEncode({
        'format': GameProvider.backupFormat,
        'formatVersion': GameProvider.backupFormatVersion,
        'games': [a, b],
      });

      await provider.importFromJsonString(backup);

      expect(await ApiKeyStore.load(), {'openai': 'sk-a', 'anthropic': 'sk-b'});
    });

    test('legacy export moves its API keys into the key store', () async {
      await provider.importFromJsonString(jsonEncode(legacyGameJson()));

      expect(await ApiKeyStore.load(), {'openai': 'sk-legacy'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_legacy-1'), isNot(contains('sk-legacy')));
    });
  });

  group('GameProvider startup migration', () {
    test('strips API keys from stored saves into the key store', () async {
      final legacy = legacyGameJson(id: 'old');
      SharedPreferences.setMockInitialValues({
        'gameIds': ['old'],
        'game_old': jsonEncode(legacy),
        'lastPlayedGameId': 'old',
      });

      final provider = GameProvider();
      // Let async loading finish.
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_old'), isNot(contains('sk-legacy')));
      expect(await ApiKeyStore.load(), {'openai': 'sk-legacy'});
      expect(provider.currentGame?.aiConfig.aiApiKeys['openai'], 'sk-legacy');
    });
  });

  group('Dispose', () {
    test('a save pending at dispose is written, without errors', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = GameProvider();
      await provider.createGame('Before');
      final game = provider.currentGame!;
      game.name = 'After';
      unawaited(provider.persistAndNotify()); // debounced, still pending

      provider.dispose();
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(Duration.zero);
      }

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_${game.id}'), contains('"After"'));
      expect(prefs.getStringList('gameIds'), [game.id]);
    });
  });

  group('Debounced saves', () {
    test('rapid changes are written once after the debounce delay', () {
      fakeAsync((async) {
        SharedPreferences.setMockInitialValues({});
        final provider = GameProvider();
        provider.createGame('Debounce');
        async.flushMicrotasks();

        final game = provider.currentGame!;
        game.name = 'Changed 1';
        provider.persistAndNotify();
        game.name = 'Changed 2';
        provider.persistAndNotify();
        async.flushMicrotasks();

        expect(provider.hasPendingSave, isTrue);
        String? stored() {
          String? value;
          SharedPreferences.getInstance()
              .then((p) => value = p.getString('game_${game.id}'));
          async.flushMicrotasks();
          return value;
        }

        expect(stored(), isNot(contains('Changed')));

        async.elapse(GameProvider.saveDebounce);
        expect(provider.hasPendingSave, isFalse);
        expect(stored(), contains('Changed 2'));
      });
    });

    test('flushPendingSave writes immediately', () async {
      SharedPreferences.setMockInitialValues({});
      final provider = GameProvider();
      await provider.createGame('Flush');
      provider.currentGame!.name = 'Flushed';
      await provider.persistAndNotify();

      await provider.flushPendingSave();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('game_${provider.currentGame!.id}'),
          contains('Flushed'));
      expect(provider.hasPendingSave, isFalse);
    });
  });

  test('deleting the current game cancels its pending save', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({});
      final provider = GameProvider();
      provider.createGame('Doomed');
      async.flushMicrotasks();
      final id = provider.currentGame!.id;

      provider.persistAndNotify();
      provider.deleteGame(id);
      async.elapse(GameProvider.saveDebounce * 2);

      String? value = 'unset';
      SharedPreferences.getInstance()
          .then((p) => value = p.getString('game_$id'));
      async.flushMicrotasks();
      expect(value, isNull);
    });
  });
}
