import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/ai_config.dart';
import '../models/game.dart';
import '../providers/ai_config_provider.dart';
import '../providers/ai_image_provider.dart';
import '../services/ai_image/image_backend.dart';
import '../services/ai_image/openai_compatible_image_backend.dart';
import '../services/api_key_store.dart';
import '../services/openrouter_auth.dart';
import 'common/app_snackbar.dart';

/// AI image generation settings, used on the game settings screen and the
/// new game screen.
///
/// On the game settings screen changes are saved to the current game at
/// once. On the new game screen ([isNewGame]) they are kept in a draft and
/// reported through [onNewGameSettingsChanged].
class AiImageGenerationSettingsWidget extends StatefulWidget {
  final Game game;
  final AiConfigProvider aiConfigProvider;
  final bool initiallyExpanded;
  final bool showDividers;
  final bool showHelpText;
  final VoidCallback? onSettingsChanged;
  final bool isNewGame;
  final void Function(AiConfig draft)? onNewGameSettingsChanged;

  const AiImageGenerationSettingsWidget({
    super.key,
    required this.game,
    required this.aiConfigProvider,
    this.initiallyExpanded = false,
    this.showDividers = true,
    this.showHelpText = true,
    this.onSettingsChanged,
    this.isNewGame = false,
    this.onNewGameSettingsChanged,
  });

  @override
  State<AiImageGenerationSettingsWidget> createState() =>
      _AiImageGenerationSettingsWidgetState();
}

class _AiImageGenerationSettingsWidgetState
    extends State<AiImageGenerationSettingsWidget> {
  final _openRouterKeyController = TextEditingController();
  final _customKeyController = TextEditingController();
  final _endpointController = TextEditingController();
  final _modelController = TextEditingController();
  final _directionController = TextEditingController();

  /// New-game mode only: the settings being prepared.
  AiConfig? _draft;
  bool _showKey = false;
  bool _signingIn = false;
  Future<List<ImageModelInfo>>? _modelsFuture;
  String? _modelsFor;

  AiConfig get _config => _draft ?? widget.game.aiConfig;

  @override
  void initState() {
    super.initState();
    if (widget.isNewGame) {
      _draft = AiConfig();
      // Keys are shared across games; show any already on this device.
      ApiKeyStore.load().then((keys) {
        if (!mounted) return;
        setState(() => _draft!.aiApiKeys.addAll(keys));
        _syncControllers();
      });
    }
    _syncControllers();
  }

  void _syncControllers() {
    final c = _config;
    _setIfChanged(_openRouterKeyController,
        c.getAiApiKey(AiConfig.openRouterProvider) ?? '');
    _setIfChanged(
        _customKeyController, c.getAiApiKey(AiConfig.customProvider) ?? '');
    _setIfChanged(_endpointController, c.customImageEndpoint ?? '');
    _setIfChanged(_modelController,
        c.aiImageProvider == AiConfig.customProvider ? c.imageModel ?? '' : '');
    _setIfChanged(_directionController, c.savedArtisticDirection ?? '');
  }

  static void _setIfChanged(TextEditingController controller, String value) {
    if (controller.text != value) controller.text = value;
  }

  @override
  void didUpdateWidget(AiImageGenerationSettingsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isNewGame && oldWidget.game.id != widget.game.id) {
      _modelsFuture = null;
      _syncControllers();
    }
  }

  @override
  void dispose() {
    _openRouterKeyController.dispose();
    _customKeyController.dispose();
    _endpointController.dispose();
    _modelController.dispose();
    _directionController.dispose();
    super.dispose();
  }

  // --- Applying changes -----------------------------------------------------

  /// Applies [draftChange] to the draft (new game) or runs [save] against
  /// the current game.
  Future<void> _apply(
    void Function(AiConfig draft) draftChange,
    Future<void> Function(AiConfigProvider provider) save,
  ) async {
    if (_draft != null) {
      setState(() => draftChange(_draft!));
      widget.onNewGameSettingsChanged?.call(_draft!);
    } else {
      await save(widget.aiConfigProvider);
      if (mounted) setState(() {});
      widget.onSettingsChanged?.call();
    }
  }

  Future<void> _setEnabled(bool value) => _apply(
        (d) => d.aiImageGenerationEnabled = value,
        (p) => p.updateAiImageGenerationEnabled(value),
      );

  Future<void> _setProvider(String provider) async {
    await _apply(
      (d) {
        if (d.aiImageProvider != provider) d.imageModel = null;
        d.aiImageProvider = provider;
        d.retiredImageProvider = null;
      },
      (p) => p.updateAiImageProvider(provider),
    );
    _modelsFuture = null;
    _syncControllers();
  }

  Future<void> _setModel(String? model) => _apply(
        (d) => d.imageModel =
            (model == null || model.trim().isEmpty) ? null : model.trim(),
        (p) => p.updateImageModel(model),
      );

  Future<void> _setEndpoint(String url) async {
    await _apply(
      (d) => d.customImageEndpoint = url.trim().isEmpty ? null : url.trim(),
      (p) => p.updateCustomImageEndpoint(url),
    );
    _modelsFuture = null;
  }

  Future<void> _setKey(String provider, String key) => _apply(
        (d) => key.isEmpty ? d.removeAiApiKey(provider) : d.setAiApiKey(provider, key),
        (p) => key.isEmpty ? p.removeAiApiKey(provider) : p.updateAiApiKey(provider, key),
      );

  Future<void> _setDirection(String value) => _apply(
        (d) => d.artisticDirection = value,
        (p) => p.updateArtisticDirection(value),
      );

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
      await _setKey(AiConfig.openRouterProvider, key);
      _syncControllers();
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

  Future<void> _savePastedOpenRouterKey() async {
    final key = _openRouterKeyController.text.trim();
    if (key.isEmpty) return;
    await _setKey(AiConfig.openRouterProvider, key);
  }

  Future<void> _openLink(String url) async {
    if (!await launchUrl(Uri.parse(url)) && mounted) {
      showAppSnackBar(context, 'Could not open $url', type: SnackType.error);
    }
  }

  // --- Models -----------------------------------------------------------------

  Future<List<ImageModelInfo>> _models({bool refresh = false}) {
    final key = '${_config.aiImageProvider}|${_config.customImageEndpoint}|'
        '${_config.imageApiKey?.length}';
    if (refresh || _modelsFuture == null || _modelsFor != key) {
      _modelsFor = key;
      _modelsFuture = context
          .read<AiImageProvider>()
          .listModels(_config, refresh: refresh);
    }
    return _modelsFuture!;
  }

  // --- UI ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final enabled = config.aiImageGenerationEnabled;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        if (widget.showDividers) const Divider(),
        ExpansionTile(
          title: const Text(
            'AI Image Generation',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            !enabled
                ? 'Disabled'
                : config.isAiImageGenerationAvailable()
                    ? 'Ready'
                    : 'Needs setup',
            style: TextStyle(
              color: enabled ? colorScheme.primary : colorScheme.outline,
            ),
          ),
          initiallyExpanded: widget.initiallyExpanded,
          children: [
            SwitchListTile(
              title: const Text('Enable AI Image Generation'),
              subtitle: const Text(
                  'Generate pictures for characters, locations and journal entries'),
              value: enabled,
              onChanged: _setEnabled,
            ),
            if (enabled) ...[
              if (config.retiredImageProvider != null)
                _notice(
                  context,
                  Icons.info_outline,
                  '${config.retiredImageProvider} is no longer supported. '
                  'Choose OpenRouter below to keep generating images; it '
                  'offers many image models with one account.',
                ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: AiConfig.openRouterProvider,
                      label: Text('OpenRouter'),
                      icon: Icon(Icons.hub_outlined),
                    ),
                    ButtonSegment(
                      value: AiConfig.customProvider,
                      label: Text('Custom endpoint'),
                      icon: Icon(Icons.dns_outlined),
                    ),
                  ],
                  emptySelectionAllowed: true,
                  selected: {
                    if (config.aiImageProvider != null) config.aiImageProvider!,
                  },
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) _setProvider(selection.first);
                  },
                ),
              ),
              if (config.aiImageProvider == AiConfig.openRouterProvider)
                ..._openRouterSection(context, config),
              if (config.aiImageProvider == AiConfig.customProvider)
                ..._customSection(context, config),
              if (config.aiImageProvider != null)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: TextField(
                    controller: _directionController,
                    decoration: const InputDecoration(
                      labelText: 'Artistic direction',
                      hintText: AiConfig.defaultArtisticDirection,
                      helperText: 'Added to every image prompt',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                    onChanged: _setDirection,
                  ),
                ),
              if (widget.showHelpText)
                _notice(
                  context,
                  Icons.lock_outline,
                  'Images are generated with your own account, which is '
                  'billed for them. Keys are kept on this device only and '
                  'are never included in exported games.',
                ),
            ],
          ],
        ),
        if (widget.showDividers) const Divider(),
      ],
    );
  }

  List<Widget> _openRouterSection(BuildContext context, AiConfig config) {
    final key = config.getAiApiKey(AiConfig.openRouterProvider) ?? '';
    final connected = key.isNotEmpty;
    // On web, signing in leaves the page; from the new-game form that
    // would lose what the player has typed.
    final canSignIn =
        OpenRouterAuth.isSupported && !(kIsWeb && widget.isNewGame);

    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: connected
            ? Row(
                children: [
                  Icon(Icons.check_circle,
                      color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Connected to OpenRouter')),
                  TextButton(
                    onPressed: () => _openLink(OpenRouterAuth.keysPageUrl),
                    child: const Text('Manage'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await _setKey(AiConfig.openRouterProvider, '');
                      _syncControllers();
                    },
                    child: const Text('Disconnect'),
                  ),
                ],
              )
            : Column(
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
                  else if (kIsWeb && widget.isNewGame)
                    const Text(
                        'You can sign in with OpenRouter from Game Settings '
                        'after creating the game, or paste a key below.'),
                  const SizedBox(height: 8),
                  Text(
                    canSignIn ? 'Or paste an API key:' : 'Paste an OpenRouter API key:',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
      ),
      if (!connected)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            controller: _openRouterKeyController,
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
            onSubmitted: (_) => _savePastedOpenRouterKey(),
          ),
        ),
      if (!connected)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              TextButton(
                onPressed: () => _openLink(OpenRouterAuth.keysPageUrl),
                child: const Text('Create a key'),
              ),
              const Spacer(),
              OutlinedButton(
                onPressed: _savePastedOpenRouterKey,
                child: const Text('Save key'),
              ),
            ],
          ),
        ),
      _modelPicker(context, config),
    ];
  }

  Widget _modelPicker(BuildContext context, AiConfig config) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: FutureBuilder<List<ImageModelInfo>>(
        future: _models(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return Row(
              children: [
                Expanded(
                  child: Text('Could not load the model list: ${snapshot.error}'),
                ),
                TextButton(
                  onPressed: () => setState(() => _models(refresh: true)),
                  child: const Text('Retry'),
                ),
              ],
            );
          }
          final models = snapshot.data ?? const [];
          final selected =
              context.read<AiImageProvider>().effectiveModel(config, models);
          final hasSelected = models.any((m) => m.id == selected);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('model-$selected-${models.length}'),
                initialValue: hasSelected ? selected : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Image model',
                  border: const OutlineInputBorder(),
                  helperText: selected != null && !hasSelected
                      ? '"$selected" is no longer offered; choose another'
                      : null,
                ),
                items: [
                  for (final m in models)
                    DropdownMenuItem(
                      value: m.id,
                      child: Text(m.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: _setModel,
              ),
              TextButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Compare models and prices'),
                onPressed: () =>
                    _openLink('https://openrouter.ai/collections/image-models'),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _customSection(BuildContext context, AiConfig config) {
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: _endpointController,
          decoration: const InputDecoration(
            labelText: 'Endpoint URL',
            hintText: OpenAiCompatibleImageBackend.openAiBaseUrl,
            helperText: 'Any server with an OpenAI-compatible images API',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          onChanged: _setEndpoint,
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: _customKeyController,
          decoration: InputDecoration(
            labelText: 'API key (if the server needs one)',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _showKey ? 'Hide key' : 'Show key',
              icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showKey = !_showKey),
            ),
          ),
          obscureText: !_showKey,
          onChanged: (v) => _setKey(AiConfig.customProvider, v.trim()),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: _modelController,
          decoration: InputDecoration(
            labelText: 'Model',
            hintText: 'e.g. gpt-image-2',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'Choose from the server\'s models',
              icon: const Icon(Icons.list),
              onPressed: (config.customImageEndpoint ?? '').isEmpty
                  ? null
                  : () => _pickCustomModel(context),
            ),
          ),
          onChanged: _setModel,
        ),
      ),
      if (kIsWeb)
        _notice(
          context,
          Icons.info_outline,
          'In the browser, the server must allow requests from this site '
          '(CORS). OpenAI does; for a local server, add this site\'s address '
          'to its allowed origins.',
        ),
    ];
  }

  Future<void> _pickCustomModel(BuildContext context) async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Choose a model'),
        content: SizedBox(
          width: 400,
          child: FutureBuilder<List<ImageModelInfo>>(
            future: _models(refresh: true),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox(
                    height: 80, child: Center(child: CircularProgressIndicator()));
              }
              if (snapshot.hasError) {
                return Text('Could not load models: ${snapshot.error}');
              }
              final models = snapshot.data ?? const [];
              if (models.isEmpty) {
                return const Text('The server listed no image models. '
                    'Type the model name instead.');
              }
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final m in models)
                    ListTile(
                      title: Text(m.name),
                      onTap: () => Navigator.pop(dialogContext, m.id),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (chosen == null) return;
    _modelController.text = chosen;
    await _setModel(chosen);
  }

  Widget _notice(BuildContext context, IconData icon, String text) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}
