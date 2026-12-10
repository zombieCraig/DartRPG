import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/logging_service.dart';

/// App-wide storage for AI provider API keys.
///
/// Keys are kept out of game save files so that exporting or sharing a game
/// never leaks credentials. They are shared across all games on this device.
class ApiKeyStore {
  static const String _prefsKey = 'aiApiKeys';

  static Future<Map<String, String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (e) {
      LoggingService().error(
        'Failed to read stored API keys',
        tag: 'ApiKeyStore',
        error: e,
      );
      return {};
    }
  }

  static Future<void> save(Map<String, String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    if (keys.isEmpty) {
      await prefs.remove(_prefsKey);
    } else {
      await prefs.setString(_prefsKey, jsonEncode(keys));
    }
  }

  /// Stores [key] for [provider], replacing any existing key.
  static Future<void> setKey(String provider, String key) async {
    final keys = await load();
    keys[provider] = key;
    await save(keys);
  }

  /// Adds [keys] for providers that don't already have a stored key.
  /// Returns the merged result.
  static Future<Map<String, String>> mergeMissing(
      Map<String, String> keys) async {
    final stored = await load();
    final merged = {...keys, ...stored};
    if (merged.length != stored.length) {
      await save(merged);
    }
    return merged;
  }
}
