import 'dart:async';

import 'package:web/web.dart' as web;

import '../utils/logging_service.dart';
import 'openrouter_auth.dart';

const _verifierKey = 'openrouter_pkce_verifier';
const _stateKey = 'openrouter_pkce_state';

bool get isSignInSupported => true;

/// The page's own address without query or fragment, which OpenRouter
/// sends the player back to.
Uri _callbackUri() => Uri.base.replace(query: '', fragment: '').removeFragment();

String _clean(Uri uri) {
  final s = uri.toString();
  return s.endsWith('?') ? s.substring(0, s.length - 1) : s;
}

Future<String?> startSignIn() {
  final verifier = OpenRouterAuth.generateVerifier();
  final state = OpenRouterAuth.generateVerifier();
  web.window.sessionStorage.setItem(_verifierKey, verifier);
  web.window.sessionStorage.setItem(_stateKey, state);
  final uri = OpenRouterAuth.buildAuthUri(
    callbackUrl: _clean(_callbackUri()),
    codeChallenge: OpenRouterAuth.challengeFor(verifier),
    state: state,
  );
  web.window.location.assign(uri.toString());
  // The page is navigating away.
  return Completer<String?>().future;
}

Future<String?> completeRedirectSignIn() async {
  final params = Uri.base.queryParameters;
  final code = params['code'];
  final verifier = web.window.sessionStorage.getItem(_verifierKey);
  if (code == null || verifier == null) return null;

  final expectedState = web.window.sessionStorage.getItem(_stateKey);
  web.window.sessionStorage.removeItem(_verifierKey);
  web.window.sessionStorage.removeItem(_stateKey);
  // Drop ?code= from the address bar so a reload doesn't reuse it.
  web.window.history.replaceState(null, '', _clean(_callbackUri()));

  if (expectedState != null && params['state'] != expectedState) {
    LoggingService().warning('OpenRouter sign-in state mismatch; ignored',
        tag: 'OpenRouterAuth');
    throw Exception('the sign-in response did not match this request');
  }
  return OpenRouterAuth.exchangeCode(code, verifier);
}
