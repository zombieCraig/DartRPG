import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/openrouter_auth.dart';
import '../common/app_snackbar.dart';

/// Opens [url] in the browser, with a message if that fails.
Future<void> openAiLink(BuildContext context, String url) async {
  if (!await launchUrl(Uri.parse(url)) && context.mounted) {
    showAppSnackBar(context, 'Could not open $url', type: SnackType.error);
  }
}

/// The OpenRouter account section shared by the image and text settings:
/// shows the connection, or offers sign-in and a field to paste a key.
class OpenRouterConnection extends StatefulWidget {
  const OpenRouterConnection({
    super.key,
    required this.currentKey,
    required this.onKeyChanged,
    this.allowSignIn = true,
    this.signInUnavailableNote,
    this.connectedNote,
  });

  /// The saved key, or null / empty when not connected.
  final String? currentKey;

  /// Saves a new key; an empty string disconnects.
  final Future<void> Function(String key) onKeyChanged;

  /// False hides the sign-in button (e.g. on web from the new-game form,
  /// where leaving the page would lose the form).
  final bool allowSignIn;

  /// Shown in place of the sign-in button when [allowSignIn] is false.
  final String? signInUnavailableNote;

  /// Extra line under "Connected to OpenRouter".
  final String? connectedNote;

  @override
  State<OpenRouterConnection> createState() => _OpenRouterConnectionState();
}

class _OpenRouterConnectionState extends State<OpenRouterConnection> {
  final _keyController = TextEditingController();
  bool _showKey = false;
  bool _signingIn = false;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    setState(() => _signingIn = true);
    try {
      final key = await OpenRouterAuth.signIn();
      if (!mounted) return;
      if (key == null) {
        showAppSnackBar(context, 'OpenRouter sign-in was not completed.',
            type: SnackType.warning);
        return;
      }
      await widget.onKeyChanged(key);
      if (!mounted) return;
      showAppSnackBar(context, 'Connected to OpenRouter.',
          type: SnackType.success);
    } catch (e) {
      if (!mounted) return;
      showAppSnackBar(context, 'Could not connect to OpenRouter: $e',
          type: SnackType.error);
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _savePastedKey() async {
    final key = _keyController.text.trim();
    if (key.isEmpty) return;
    await widget.onKeyChanged(key);
    _keyController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final connected = (widget.currentKey ?? '').isNotEmpty;
    final canSignIn = OpenRouterAuth.isSupported && widget.allowSignIn;

    if (connected) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                const Expanded(child: Text('Connected to OpenRouter')),
                TextButton(
                  onPressed: () =>
                      openAiLink(context, OpenRouterAuth.keysPageUrl),
                  child: const Text('Manage'),
                ),
                TextButton(
                  onPressed: () => widget.onKeyChanged(''),
                  child: const Text('Disconnect'),
                ),
              ],
            ),
            if (widget.connectedNote != null)
              Text(widget.connectedNote!,
                  style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canSignIn)
            FilledButton.icon(
              icon: _signingIn
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: const Text('Sign in with OpenRouter'),
              onPressed: _signingIn ? null : _signIn,
            )
          else if (widget.signInUnavailableNote != null)
            Text(widget.signInUnavailableNote!),
          const SizedBox(height: 8),
          Text(
            canSignIn ? 'Or paste an API key:' : 'Paste an OpenRouter API key:',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _keyController,
            decoration: InputDecoration(
              labelText: 'OpenRouter API key',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: _showKey ? 'Hide key' : 'Show key',
                icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _showKey = !_showKey),
              ),
            ),
            obscureText: !_showKey,
            onSubmitted: (_) => _savePastedKey(),
          ),
          Row(
            children: [
              TextButton(
                onPressed: () =>
                    openAiLink(context, OpenRouterAuth.keysPageUrl),
                child: const Text('Create a key'),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: _savePastedKey,
                child: const Text('Save key'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
