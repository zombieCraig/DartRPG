import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'api_key_store.dart';
import 'openrouter_auth_stub.dart'
    if (dart.library.js_interop) 'openrouter_auth_web.dart'
    if (dart.library.io) 'openrouter_auth_io.dart' as platform;

/// "Sign in with OpenRouter": OAuth with PKCE, which needs no client secret
/// and no server of our own. The result is an OpenRouter API key tied to the
/// player's account, billed to their credits and revocable on openrouter.ai.
class OpenRouterAuth {
  static const String providerId = 'openrouter';
  static const String authUrl = 'https://openrouter.ai/auth';
  static const String exchangeUrl = 'https://openrouter.ai/api/v1/auth/keys';
  static const String keysPageUrl = 'https://openrouter.ai/settings/keys';

  /// Shown once on the start screen after returning from the web sign-in.
  static String? pendingNotice;

  /// Whether this platform can run the sign-in flow (web and desktop).
  /// Elsewhere the player pastes a key.
  static bool get isSupported => platform.isSignInSupported;

  /// Web: leaves the app for openrouter.ai, so the returned future never
  /// completes; the key is picked up by [completeRedirectSignIn] on return.
  /// Desktop: opens the browser and resolves with the new key, or null if
  /// the player didn't finish.
  static Future<String?> signIn() => platform.startSignIn();

  /// Web only: finishes a sign-in when the page loads with `?code=`.
  /// Stores the key app-wide and sets [pendingNotice]. Call before runApp.
  static Future<void> completeRedirectSignIn() async {
    try {
      final key = await platform.completeRedirectSignIn();
      if (key == null) return;
      await ApiKeyStore.setKey(providerId, key);
      pendingNotice = 'Connected to OpenRouter. AI images are ready to use.';
    } catch (e) {
      pendingNotice = 'Could not connect to OpenRouter: $e';
    }
  }

  static String generateVerifier([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return _base64UrlNoPad(bytes);
  }

  static String challengeFor(String verifier) =>
      _base64UrlNoPad(sha256.convert(utf8.encode(verifier)).bytes);

  static Uri buildAuthUri({
    required String callbackUrl,
    required String codeChallenge,
    String? state,
  }) =>
      Uri.parse(authUrl).replace(queryParameters: {
        'callback_url': callbackUrl,
        'code_challenge': codeChallenge,
        'code_challenge_method': 'S256',
        'key_label': 'Fe-Runners Journal',
        if (state != null) 'state': state,
      });

  /// Swaps the one-time [code] for an API key.
  static Future<String> exchangeCode(
    String code,
    String verifier, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    final response = await c.post(
      Uri.parse(exchangeUrl),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'code': code,
        'code_verifier': verifier,
        'code_challenge_method': 'S256',
      }),
    );
    if (response.statusCode != 200) {
      throw Exception(response.statusCode == 400 || response.statusCode == 403
          ? 'the sign-in code was invalid or expired; please try again'
          : 'OpenRouter answered HTTP ${response.statusCode}');
    }
    final key = (jsonDecode(response.body) as Map)['key'];
    if (key is! String || key.isEmpty) {
      throw Exception('OpenRouter returned no key');
    }
    return key;
  }

  static String _base64UrlNoPad(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}
