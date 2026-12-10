import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/ai_config.dart';
import '../../models/game.dart';
import '../../providers/ai_config_provider.dart';
import '../../providers/ai_text_provider.dart';
import '../../services/ai_text/chat_backend.dart';
import 'openrouter_connection.dart';

/// Game settings for AI text: oracle interpretation and the Sentient AI's
/// voice. Changes are saved to the current game at once.
class AiTextSettingsWidget extends StatefulWidget {
  const AiTextSettingsWidget({
    super.key,
    required this.game,
    required this.aiConfigProvider,
    this.initiallyExpanded = false,
    this.onSettingsChanged,
  });

  final Game game;
  final AiConfigProvider aiConfigProvider;
  final bool initiallyExpanded;
  final VoidCallback? onSettingsChanged;

  @override
  State<AiTextSettingsWidget> createState() => _AiTextSettingsWidgetState();
}

class _AiTextSettingsWidgetState extends State<AiTextSettingsWidget> {
  final _endpointController = TextEditingController();
  final _customKeyController = TextEditingController();
  final _modelController = TextEditingController();
  bool _showKey = false;

  AiConfig get _config => widget.game.aiConfig;

  @override
  void initState() {
    super.initState();
    _syncControllers();
  }

  @override
  void didUpdateWidget(AiTextSettingsWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.game.id != widget.game.id) _syncControllers();
  }

  void _syncControllers() {
    final c = _config;
    _endpointController.text = c.customTextEndpoint ?? '';
    _customKeyController.text = c.getAiApiKey(AiConfig.customTextKey) ?? '';
    _modelController.text =
        c.aiTextProvider == AiConfig.customProvider ? c.textModel ?? '' : '';
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _customKeyController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _save(Future<void> Function(AiConfigProvider p) change) async {
    await change(widget.aiConfigProvider);
    if (mounted) setState(() {});
    widget.onSettingsChanged?.call();
  }

  Future<void> _setProvider(String provider) async {
    await _save((p) => p.updateAiTextProvider(provider));
    _syncControllers();
  }

  Future<void> _setKey(String slot, String key) => _save((p) =>
      key.isEmpty ? p.removeAiApiKey(slot) : p.updateAiApiKey(slot, key));

  Future<void> _chooseModel() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => _TextModelPickerDialog(
        models: context.read<AiTextProvider>().listModels(_config),
        selected: _config.textModel,
      ),
    );
    if (chosen == null) return;
    await _save((p) => p.updateTextModel(chosen));
    _modelController.text =
        _config.aiTextProvider == AiConfig.customProvider ? chosen : '';
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final enabled = config.aiTextEnabled;
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        ExpansionTile(
          title: const Text(
            'AI Text',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            !enabled
                ? 'Disabled'
                : config.isAiTextAvailable()
                    ? 'Ready'
                    : 'Needs setup',
            style: TextStyle(
              color: enabled ? colorScheme.primary : colorScheme.outline,
            ),
          ),
          initiallyExpanded: widget.initiallyExpanded,
          children: [
            SwitchListTile(
              title: const Text('Enable AI Text'),
              subtitle: const Text('Interpret oracle results and give the '
                  'Sentient AI a voice. Suggestions are only added to the '
                  'journal when you choose.'),
              value: enabled,
              onChanged: (v) => _save((p) => p.updateAiTextEnabled(v)),
            ),
            if (enabled) ...[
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
                    if (config.aiTextProvider != null) config.aiTextProvider!,
                  },
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) _setProvider(selection.first);
                  },
                ),
              ),
              if (config.aiTextProvider == AiConfig.openRouterProvider)
                ..._openRouterSection(context, config),
              if (config.aiTextProvider == AiConfig.customProvider)
                ..._customSection(context, config),
              if (config.aiTextProvider != null)
                SwitchListTile(
                  title: const Text('Share story context'),
                  subtitle: const Text('Send your main character and the '
                      'end of the journal entry you are writing, so '
                      'suggestions fit the scene.'),
                  value: config.aiTextShareJournal,
                  onChanged: (v) => _save((p) => p.updateAiTextShareJournal(v)),
                ),
              _notice(
                context,
                Icons.lock_outline,
                'Requests go to the service you choose and are billed to '
                'your account. Keys stay on this device and are never '
                'included in exported games.',
              ),
            ],
          ],
        ),
      ],
    );
  }

  List<Widget> _openRouterSection(BuildContext context, AiConfig config) {
    final model = config.textModel;
    return [
      OpenRouterConnection(
        currentKey: config.getAiApiKey(AiConfig.openRouterProvider),
        onKeyChanged: (key) => _setKey(AiConfig.openRouterProvider, key),
        connectedNote: 'The same connection is used for AI images.',
      ),
      ListTile(
        title: const Text('Model'),
        subtitle: Text(model ??
            'Default: Claude Haiku, latest version '
                '(${ChatBackend.preferredOpenRouterModel})'),
        trailing: Wrap(
          spacing: 4,
          children: [
            if (model != null)
              TextButton(
                onPressed: () => _save((p) => p.updateTextModel(null)),
                child: const Text('Use default'),
              ),
            OutlinedButton(
              onPressed: _chooseModel,
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _customSection(BuildContext context, AiConfig config) {
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: _endpointController,
          decoration: const InputDecoration(
            labelText: 'Server URL',
            hintText: 'http://localhost:11434/v1',
            helperText: 'Any OpenAI-compatible server: Ollama, LM Studio, '
                'OpenAI, ...',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
          onChanged: (url) => _save((p) => p.updateCustomTextEndpoint(url)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TextField(
          controller: _customKeyController,
          decoration: InputDecoration(
            labelText: 'API key (optional)',
            helperText: 'Local servers usually need none',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _showKey ? 'Hide key' : 'Show key',
              icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showKey = !_showKey),
            ),
          ),
          obscureText: !_showKey,
          onChanged: (key) => _setKey(AiConfig.customTextKey, key.trim()),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _modelController,
                decoration: const InputDecoration(
                  labelText: 'Model',
                  hintText: 'e.g. llama3.2',
                  border: OutlineInputBorder(),
                ),
                onChanged: (m) => _save((p) => p.updateTextModel(m)),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: (config.customTextEndpoint ?? '').isEmpty
                  ? null
                  : _chooseModel,
              child: const Text('Choose'),
            ),
          ],
        ),
      ),
      if (kIsWeb)
        _notice(
          context,
          Icons.info_outline,
          'In the browser, the server must allow requests from this site. '
          'For Ollama, start it with OLLAMA_ORIGINS set to this page\'s '
          'address (or *). LM Studio has a CORS option in its server '
          'settings.',
        ),
    ];
  }

  Widget _notice(BuildContext context, IconData icon, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.outline),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

/// Searchable list of text models with prices.
class _TextModelPickerDialog extends StatefulWidget {
  const _TextModelPickerDialog({required this.models, this.selected});

  final Future<List<TextModelInfo>> models;
  final String? selected;

  @override
  State<_TextModelPickerDialog> createState() => _TextModelPickerDialogState();
}

class _TextModelPickerDialogState extends State<_TextModelPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Choose a text model'),
      content: SizedBox(
        width: 480,
        height: 480,
        child: FutureBuilder<List<TextModelInfo>>(
          future: widget.models,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Text('Could not load models: ${snapshot.error}'),
              );
            }
            final q = _query.toLowerCase();
            final models = (snapshot.data ?? const <TextModelInfo>[])
                .where((m) =>
                    q.isEmpty ||
                    m.name.toLowerCase().contains(q) ||
                    m.id.toLowerCase().contains(q))
                .toList();
            return Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search models',
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: models.isEmpty
                      ? const Center(child: Text('No models found'))
                      : ListView.builder(
                          itemCount: models.length,
                          itemBuilder: (context, i) {
                            final m = models[i];
                            return ListTile(
                              selected: m.id == widget.selected,
                              title: Text(m.name),
                              subtitle: Text([
                                m.id,
                                if (m.priceLabel != null) m.priceLabel!,
                              ].join(' · ')),
                              onTap: () => Navigator.pop(context, m.id),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
