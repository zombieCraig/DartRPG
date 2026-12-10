import 'dart:convert';

import 'package:dart_rpg/services/openrouter_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('OpenRouterAuth PKCE', () {
    test('challenge is base64url SHA-256 without padding', () {
      // Expected value computed independently with Python's hashlib.
      expect(
        OpenRouterAuth.challengeFor('dBjftJeZ4CVP-mJ92K9qXiCaRQ7BcsZd6QZaL6-DcT8'),
        '14go2_Qw5gMXVlh0AzFSS--fFuALM2Tb-s7Cq1lqeUA',
      );
    });

    test('verifiers are random, URL-safe and unpadded', () {
      final a = OpenRouterAuth.generateVerifier();
      final b = OpenRouterAuth.generateVerifier();
      expect(a, isNot(b));
      expect(a, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    });

    test('authorization URL carries the callback, challenge and state', () {
      final uri = OpenRouterAuth.buildAuthUri(
        callbackUrl: 'https://zombiecraig.github.io/DartRPG/',
        codeChallenge: 'abc',
        state: 'xyz',
      );
      expect(uri.origin, 'https://openrouter.ai');
      expect(uri.path, '/auth');
      expect(uri.queryParameters, {
        'callback_url': 'https://zombiecraig.github.io/DartRPG/',
        'code_challenge': 'abc',
        'code_challenge_method': 'S256',
        'key_label': 'Fe-Runners Journal',
        'state': 'xyz',
      });
    });

    test('exchanges the code for a key', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), OpenRouterAuth.exchangeUrl);
        expect(jsonDecode(request.body), {
          'code': 'c0de',
          'code_verifier': 'v',
          'code_challenge_method': 'S256',
        });
        return http.Response(jsonEncode({'key': 'sk-or-v1-abc'}), 200);
      });
      expect(await OpenRouterAuth.exchangeCode('c0de', 'v', client: client),
          'sk-or-v1-abc');
    });

    test('an expired code gives a clear error', () async {
      final client = MockClient((_) async => http.Response('{}', 400));
      await expectLater(
        OpenRouterAuth.exchangeCode('c', 'v', client: client),
        throwsA(predicate((e) => e.toString().contains('invalid or expired'))),
      );
    });
  });
}
