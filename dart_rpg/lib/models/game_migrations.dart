/// Thrown when a save was written by a newer version of the app than this
/// one understands. Loading it could silently drop data, so it is refused.
class UnsupportedSaveVersionException implements Exception {
  final int found;
  final int supported;

  UnsupportedSaveVersionException(this.found, this.supported);

  @override
  String toString() =>
      'This game was saved by a newer version of the app (save format v$found, '
      'this app supports up to v$supported). Please update the app.';
}

/// Upgrades raw game JSON from older save formats to the current one.
///
/// To change the save format: bump [currentSchemaVersion] and add a step to
/// [_steps] keyed by the version it upgrades *from*.
class GameMigrations {
  static const int currentSchemaVersion = 1;

  static final Map<int, Map<String, dynamic> Function(Map<String, dynamic>)>
      _steps = {
    // v0 (no schemaVersion field) -> v1: API keys moved out of game saves.
    0: (json) => json..remove('aiApiKeys'),
  };

  /// Returns a copy of [json] upgraded to [currentSchemaVersion].
  static Map<String, dynamic> migrate(Map<String, dynamic> input) {
    var json = Map<String, dynamic>.of(input);
    var version = (json['schemaVersion'] as num?)?.toInt() ?? 0;
    if (version > currentSchemaVersion) {
      throw UnsupportedSaveVersionException(version, currentSchemaVersion);
    }

    while (version < currentSchemaVersion) {
      final step = _steps[version];
      if (step != null) json = step(json);
      version++;
    }
    json['schemaVersion'] = currentSchemaVersion;
    return json;
  }

  /// Reads any API keys embedded in a game JSON (older saves stored them).
  static Map<String, String> extractLegacyApiKeys(Map<String, dynamic> json) {
    final raw = json['aiApiKeys'];
    if (raw is! Map) return {};
    return raw.map((k, v) => MapEntry(k.toString(), v.toString()));
  }
}
