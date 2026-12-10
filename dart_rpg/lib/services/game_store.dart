import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/logging_service.dart';
import 'app_database.dart';

/// A storage write the platform refused (for example, storage full).
class StorageWriteException implements Exception {
  const StorageWriteException(this.key);
  final String key;
  @override
  String toString() => 'Storage refused to save "$key"';
}

/// Where full game saves live. The small bookkeeping keys (game list,
/// summaries, last played game and session) stay in SharedPreferences.
abstract class GameStore {
  /// IndexedDB on web, where localStorage is capped at about 5 MB per site;
  /// SharedPreferences elsewhere, which has no such cap.
  static GameStore platformDefault() =>
      kIsWeb ? IdbGameStore(AppDatabase.web) : PrefsGameStore();

  /// The game's save JSON, or null if there is none.
  Future<String?> read(String gameId);

  /// Saves [json]. Throws if the write did not happen.
  Future<void> write(String gameId, String json);

  Future<void> delete(String gameId);
}

/// The SharedPreferences key a game was saved under before IndexedDB.
String prefsGameKey(String gameId) => 'game_$gameId';

class PrefsGameStore implements GameStore {
  @override
  Future<String?> read(String gameId) async =>
      (await SharedPreferences.getInstance()).getString(prefsGameKey(gameId));

  @override
  Future<void> write(String gameId, String json) async {
    final prefs = await SharedPreferences.getInstance();
    final key = prefsGameKey(gameId);
    // SharedPreferences can report a failed write by returning false.
    if (!await prefs.setString(key, json)) throw StorageWriteException(key);
  }

  @override
  Future<void> delete(String gameId) async =>
      (await SharedPreferences.getInstance()).remove(prefsGameKey(gameId));
}

/// Game saves in IndexedDB. Saves made before this store existed are still in
/// SharedPreferences; each moves over the first time it is read, and its old
/// copy is removed only after the new one is written.
///
/// If IndexedDB can't be opened at all, it falls back to SharedPreferences
/// so the app keeps working as it did before.
class IdbGameStore implements GameStore {
  IdbGameStore(this._db);
  final AppDatabase _db;
  final PrefsGameStore _fallback = PrefsGameStore();
  Future<bool>? _usable;

  Future<bool> _useIdb() => _usable ??= _db.isUsable().then((usable) {
        if (!usable) {
          LoggingService().warning(
              'IndexedDB unavailable; saving games to localStorage',
              tag: 'GameStore');
        }
        return usable;
      });

  @override
  Future<String?> read(String gameId) async {
    if (!await _useIdb()) return _fallback.read(gameId);
    final stored = await _db.get(AppDatabase.gamesStore, gameId);
    if (stored is String) return stored;

    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getString(prefsGameKey(gameId));
    if (legacy == null) return null;
    try {
      await write(gameId, legacy);
      await prefs.remove(prefsGameKey(gameId));
      LoggingService().info('Moved game $gameId to IndexedDB',
          tag: 'GameStore');
    } catch (e) {
      // Keep using the localStorage copy; the move is retried next load.
      LoggingService().warning('Could not move game $gameId to IndexedDB: $e',
          tag: 'GameStore');
    }
    return legacy;
  }

  @override
  Future<void> write(String gameId, String json) async {
    if (!await _useIdb()) return _fallback.write(gameId, json);
    try {
      await _db.put(AppDatabase.gamesStore, gameId, json);
    } catch (e) {
      // Keep the platform message (e.g. QuotaExceededError) for the banner.
      throw StorageWriteException('${prefsGameKey(gameId)}: $e');
    }
  }

  @override
  Future<void> delete(String gameId) async {
    if (!await _useIdb()) return _fallback.delete(gameId);
    await _db.delete(AppDatabase.gamesStore, gameId);
    await (await SharedPreferences.getInstance())
        .remove(prefsGameKey(gameId));
  }
}
