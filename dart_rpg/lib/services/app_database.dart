import 'package:idb_shim/idb_browser.dart';
import 'package:idb_shim/idb_shim.dart';

/// The app's IndexedDB database, used on web for data too large for
/// SharedPreferences (localStorage, about 5 MB per site): full game saves and
/// image bytes.
class AppDatabase {
  AppDatabase(this._factory, {this.name = 'fe_runners'});

  /// The browser's IndexedDB. Only usable on web.
  static AppDatabase get web => _web ??= AppDatabase(idbFactoryWeb);
  static AppDatabase? _web;

  static const String gamesStore = 'games';
  static const String imagesStore = 'images';
  static const int _version = 1;

  final IdbFactory _factory;
  final String name;
  Future<Database>? _db;

  Future<Database> get _database => _db ??= _open();

  Future<Database> _open() async {
    try {
      return await _factory.open(
        name,
        version: _version,
        onUpgradeNeeded: (VersionChangeEvent event) {
          final db = event.database;
          if (event.oldVersion < 1) {
            db.createObjectStore(gamesStore);
            db.createObjectStore(imagesStore);
          }
        },
      );
    } catch (_) {
      // Let a later call retry (e.g. after the user frees up space).
      _db = null;
      rethrow;
    }
  }

  /// Whether IndexedDB can be opened. Some private-browsing modes block it.
  Future<bool> isUsable() async {
    try {
      await _database;
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Object?> get(String store, String key) async {
    final db = await _database;
    final txn = db.transaction(store, idbModeReadOnly);
    final value = await txn.objectStore(store).getObject(key);
    await txn.completed;
    return value;
  }

  /// Writes [value]. Completes only once the transaction has committed, so a
  /// quota error surfaces here rather than being lost.
  Future<void> put(String store, String key, Object value) async {
    final db = await _database;
    final txn = db.transaction(store, idbModeReadWrite);
    await txn.objectStore(store).put(value, key);
    await txn.completed;
  }

  Future<void> delete(String store, String key) async {
    final db = await _database;
    final txn = db.transaction(store, idbModeReadWrite);
    await txn.objectStore(store).delete(key);
    await txn.completed;
  }

  void close() {
    final db = _db;
    _db = null;
    db?.then((d) => d.close(), onError: (_) {});
  }
}
