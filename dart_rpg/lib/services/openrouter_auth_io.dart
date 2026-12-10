import 'dart:async';
import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import '../utils/logging_service.dart';
import 'openrouter_auth.dart';

/// Desktop only: a browser on the same machine can reach the app's loopback
/// server. Mobile apps may be suspended while the browser is open.
bool get isSignInSupported =>
    Platform.isLinux || Platform.isMacOS || Platform.isWindows;

Future<String?> completeRedirectSignIn() async => null;

Future<String?> startSignIn() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  try {
    final verifier = OpenRouterAuth.generateVerifier();
    final state = OpenRouterAuth.generateVerifier();
    final authUri = OpenRouterAuth.buildAuthUri(
      callbackUrl: 'http://localhost:${server.port}/callback',
      codeChallenge: OpenRouterAuth.challengeFor(verifier),
      state: state,
    );
    if (!await launchUrl(authUri, mode: LaunchMode.externalApplication)) {
      throw Exception('could not open the browser');
    }

    final code = await _waitForCode(server, state)
        .timeout(const Duration(minutes: 5), onTimeout: () => null);
    if (code == null) return null;
    return await OpenRouterAuth.exchangeCode(code, verifier);
  } finally {
    await server.close(force: true);
  }
}

Future<String?> _waitForCode(HttpServer server, String state) async {
  await for (final request in server) {
    if (request.uri.path != '/callback') {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      continue;
    }
    final code = request.uri.queryParameters['code'];
    final ok = code != null && request.uri.queryParameters['state'] == state;
    request.response.headers.contentType = ContentType.html;
    request.response.write(
      '<!DOCTYPE html><html><body style="font-family:sans-serif">'
      '<h2>${ok ? 'Connected to OpenRouter' : 'Sign-in was not completed'}</h2>'
      '<p>You can close this tab and return to Fe-Runners Journal.</p>'
      '</body></html>',
    );
    await request.response.close();
    if (!ok) {
      LoggingService().warning('OpenRouter sign-in returned without a valid code',
          tag: 'OpenRouterAuth');
    }
    return ok ? code : null;
  }
  return null;
}
