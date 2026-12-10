import 'dart:convert';

import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/services/app_database.dart';
import 'package:dart_rpg/services/game_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_shim.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An IndexedDB that refuses writes to one game, like a full quota.
class _QuotaDatabase extends AppDatabase {
  _QuotaDatabase(super.factory, this.failKey);
  final String failKey;

  @override
  Future<void> put(String store, String key, Object value) async {
    if (key == failKey) throw Exception('QuotaExceededError');
    return super.put(store, key, value);
  }
}

/// An IndexedDB that can't be opened (e.g. blocked in private browsing).
class _BlockedDatabase extends AppDatabase {
  _BlockedDatabase() : super(newIdbFactoryMemory());
  @override
  Future<bool> isUsable() async => false;
}

// GameProvider on web: full saves live in IndexedDB (here, idb_shim's
// in-memory implementation) instead of size-capped localStorage.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(newIdbFactoryMemory());
  });

  Future<GameProvider> loadProvider() async {
    final provider = GameProvider(store: IdbGameStore(db));
    while (provider.isLoading) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return provider;
  }

  Future<Object?> idbGame(String id) => db.get(AppDatabase.gamesStore, id);

  test('saves a new game to IndexedDB, not localStorage', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = await loadProvider();

    final game = await provider.createGame('Run');

    expect(await idbGame(game.id), isA<String>());
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('game_${game.id}'), isNull);
    // The small game list stays in SharedPreferences.
    expect(prefs.getStringList('gameIds'), [game.id]);
  });

  test('moves existing localStorage saves to IndexedDB on load', () async {
    final a = Game(name: 'Alpha', id: 'a');
    final b = Game(name: 'Beta', id: 'b');
    SharedPreferences.setMockInitialValues({
      'gameIds': ['a', 'b'],
      'game_a': a.toJsonString(),
      'game_b': b.toJsonString(),
      'lastPlayedGameId': 'a',
    });

    final provider = await loadProvider();

    expect(provider.currentGame?.name, 'Alpha');
    expect(provider.gameSummaries.map((s) => s.name), ['Alpha', 'Beta']);
    final prefs = await SharedPreferences.getInstance();
    for (final id in ['a', 'b']) {
      expect(await idbGame(id), isA<String>(), reason: id);
      expect(prefs.getString('game_$id'), isNull, reason: id);
    }

    // A second start reads from IndexedDB alone.
    final again = await loadProvider();
    expect(again.currentGame?.name, 'Alpha');
  });

  test('keeps the localStorage copy when IndexedDB refuses the move',
      () async {
    db = _QuotaDatabase(newIdbFactoryMemory(), 'a');
    final a = Game(name: 'Alpha', id: 'a');
    SharedPreferences.setMockInitialValues({
      'gameIds': ['a'],
      'game_a': a.toJsonString(),
    });

    final provider = await loadProvider();

    expect(provider.currentGame?.name, 'Alpha');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('game_a'), isNotNull);
  });

  test('a write failure part-way through an import rolls it all back',
      () async {
    db = _QuotaDatabase(newIdbFactoryMemory(), 'b');
    SharedPreferences.setMockInitialValues({});
    final provider = await loadProvider();
    final backup = jsonEncode({
      'format': GameProvider.backupFormat,
      'formatVersion': GameProvider.backupFormatVersion,
      'games': [
        Game(name: 'A', id: 'a').toJson(),
        Game(name: 'B', id: 'b').toJson(),
      ],
    });

    await expectLater(
        provider.importFromJsonString(backup), throwsA(isA<Exception>()));

    expect(provider.gameSummaries, isEmpty);
    expect(await idbGame('a'), isNull);
  });

  test('a refused save raises the save-failure banner', () async {
    db = _QuotaDatabase(newIdbFactoryMemory(), 'a');
    SharedPreferences.setMockInitialValues({
      'gameIds': ['a'],
      'game_a': Game(name: 'Alpha', id: 'a').toJsonString(),
    });
    final provider = await loadProvider();
    expect(provider.saveFailure.value, isNull);

    await provider.saveGame();

    expect(provider.saveFailure.value, contains('Storage is full'));
  });

  test('deleting a game removes it from IndexedDB and localStorage',
      () async {
    SharedPreferences.setMockInitialValues({
      'gameIds': ['a'],
      'game_a': Game(name: 'Alpha', id: 'a').toJsonString(),
    });
    final provider = await loadProvider();
    expect(await idbGame('a'), isNotNull);

    await provider.deleteGame('a');

    expect(await idbGame('a'), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('game_a'), isNull);
    expect(provider.gameSummaries, isEmpty);
  });

  test('falls back to localStorage when IndexedDB is blocked', () async {
    db = _BlockedDatabase();
    SharedPreferences.setMockInitialValues({
      'gameIds': ['a'],
      'game_a': Game(name: 'Alpha', id: 'a').toJsonString(),
    });

    final provider = await loadProvider();
    expect(provider.currentGame?.name, 'Alpha');

    final game = await provider.createGame('Run');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('game_${game.id}'), isNotNull);
    expect(provider.error, isNull);
  });
}
