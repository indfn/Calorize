import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:calorize/data/models/ai_provider.dart';
import 'package:calorize/services/ai_presets.dart';
import 'package:calorize/services/ai_routing_service.dart';
import 'package:calorize/widgets/section_card.dart';

const _custom = 'custom';
const _otherModel = '';

/// Adds or edits an AI provider. Pops the provider on save.
class AiProviderForm extends StatefulWidget {
  final AIProvider? existingProvider;

  const AiProviderForm({super.key, this.existingProvider});

  @override
  State<AiProviderForm> createState() => _AiProviderFormState();
}

class _AiProviderFormState extends State<AiProviderForm> {
  final _name = TextEditingController();
  final _apiKey = TextEditingController();
  final _baseUrl = TextEditingController();
  final _model = TextEditingController();

  String _presetId = _custom;
  String _apiType = 'openai';
  bool _googleSearch = false;
  bool _typesModel = false; // Uses a model ID that is not in the list
  bool _hideKey = true;
  bool _showErrors = false;
  bool _isBusy = false;
  ({bool ok, String message})? _testResult;

  AiPreset? get _preset => AiPreset.byId(_presetId);

  @override
  void initState() {
    super.initState();
    final existing = widget.existingProvider;
    if (existing == null) {
      _selectPreset(aiPresets.first.id);
      return;
    }
    _presetId = AiPreset.byId(existing.providerId)?.id ?? _custom;
    _apiType = AiPreset.byId(existing.apiType)?.id ?? 'openai';
    _name.text = existing.name ?? '';
    _apiKey.text = existing.apiKey ?? '';
    _baseUrl.text = existing.baseUrl ?? '';
    _model.text = existing.modelId ?? '';
    _googleSearch = existing.enableGoogleSearch ?? false;
    _typesModel = !(_preset?.models.any((m) => m.id == _model.text) ?? false);
  }

  @override
  void dispose() {
    for (final controller in [_name, _apiKey, _baseUrl, _model]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _selectPreset(String id) {
    final preset = AiPreset.byId(id);
    setState(() {
      _presetId = id;
      _apiType = preset?.id ?? 'openai';
      _name.text = preset?.label ?? '';
      _baseUrl.text = preset?.baseUrl ?? '';
      _model.text = preset?.defaultModel ?? '';
      _typesModel = preset == null;
      _showErrors = false;
      _testResult = null;
    });
  }

  // Validation

  String? get _nameError => _name.text.trim().isEmpty ? 'Give it a name' : null;
  String? get _modelError => _model.text.trim().isEmpty ? 'Choose a model' : null;
  String? get _keyError =>
      _preset != null && _apiKey.text.trim().isEmpty ? 'Paste your ${_preset!.label} key' : null;
  String? get _urlError {
    final uri = Uri.tryParse(_baseUrl.text.trim());
    return uri == null || !uri.isScheme('http') && !uri.isScheme('https') || uri.host.isEmpty
        ? 'Enter a full address, like https://api.example.com/v1'
        : null;
  }

  AIProvider _build() => AIProvider()
    ..providerId = _presetId
    ..name = _name.text.trim()
    ..apiKey = _apiKey.text.trim()
    ..baseUrl = _baseUrl.text.trim()
    ..modelId = _model.text.trim()
    ..apiType = _apiType
    ..isEnabled = widget.existingProvider?.isEnabled ?? true
    ..enableGoogleSearch = _apiType == 'google' && _googleSearch;

  bool _isValid(List<String?> errors) {
    final valid = errors.every((error) => error == null);
    if (!valid) setState(() => _showErrors = true);
    return valid;
  }

  void _save() {
    if (_isValid([_nameError, _keyError, _urlError, _modelError])) {
      Navigator.pop(context, _build());
    }
  }

  Future<void> _test() async {
    if (!_isValid([_keyError, _urlError, _modelError])) return;
    await _whileBusy(() async {
      await AiRoutingService().testProvider(_build());
      return (ok: true, message: '${_model.text.trim()} is working.');
    });
  }

  Future<void> _browseModels() async {
    if (!_isValid([_keyError, _urlError])) return;
    List<String>? models;
    await _whileBusy(() async {
      models = await AiRoutingService().listModels(_build());
      return null;
    });
    if (models == null || !mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ModelBrowser(models: models!, current: _model.text.trim()),
    );
    if (picked != null && mounted) setState(() => _model.text = picked);
  }

  Future<void> _whileBusy(Future<({bool ok, String message})?> Function() action) async {
    setState(() {
      _isBusy = true;
      _testResult = null;
    });
    ({bool ok, String message})? result;
    try {
      result = await action();
    } catch (e) {
      result = (ok: false, message: '$e');
    }
    if (mounted) {
      setState(() {
        _isBusy = false;
        _testResult = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preset = _preset;
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + MediaQuery.viewPaddingOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SheetHandle(),
          Text(
            widget.existingProvider == null ? 'Add AI provider' : 'Edit provider',
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              for (final option in aiPresets) _presetChip(option.id, option.label, option.icon),
              _presetChip(_custom, 'Custom', Icons.build_outlined),
            ],
          ),
          const SizedBox(height: 16),
          if (preset == null) ...[
            _field(_name, 'Name', error: _nameError, hint: 'My server'),
            const SizedBox(height: 12),
            _field(_baseUrl, 'Base URL', error: _urlError, hint: 'https://api.example.com/v1'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _apiType,
              decoration: InputDecoration(
                labelText: 'API type',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              items: const [
                DropdownMenuItem(value: 'openai', child: Text('OpenAI compatible')),
                DropdownMenuItem(value: 'google', child: Text('Google Gemini')),
                DropdownMenuItem(value: 'anthropic', child: Text('Anthropic Claude')),
              ],
              onChanged: (value) => setState(() => _apiType = value ?? _apiType),
            ),
            const SizedBox(height: 12),
          ],
          _field(
            _apiKey,
            preset == null ? 'API key (if needed)' : 'API key',
            error: _keyError,
            obscure: _hideKey,
            suffix: IconButton(
              onPressed: () => setState(() => _hideKey = !_hideKey),
              tooltip: _hideKey ? 'Show key' : 'Hide key',
              icon: Icon(_hideKey ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            ),
          ),
          if (preset != null && _apiKey.text.isEmpty)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(preset.keyUrl), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text('Get a key'),
              ),
            ),
          const SizedBox(height: 12),
          if (preset != null)
            DropdownButtonFormField<String>(
              key: ValueKey(_presetId),
              initialValue: _typesModel ? _otherModel : _model.text,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Model',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              ),
              items: [
                for (final model in preset.models)
                  DropdownMenuItem(value: model.id, child: Text(model.label)),
                const DropdownMenuItem(value: _otherModel, child: Text('Other')),
              ],
              onChanged: (id) => setState(() {
                _typesModel = id == _otherModel;
                _model.text = id ?? '';
                _testResult = null;
              }),
            ),
          if (_typesModel) ...[
            if (preset != null) const SizedBox(height: 12),
            _field(
              _model,
              'Model ID',
              error: _modelError,
              suffix: IconButton(
                onPressed: _isBusy ? null : _browseModels,
                tooltip: 'Browse models',
                icon: const Icon(Icons.search),
              ),
            ),
          ],
          if (_apiType == 'google')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Google Search'),
              subtitle: Text('Needs an API tier that supports it', style: muted),
              value: _googleSearch,
              onChanged: (value) => setState(() {
                _googleSearch = value;
                _testResult = null;
              }),
            ),
          if (_testResult case final result?) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    result.ok ? Icons.check_circle : Icons.error_outline,
                    size: 20,
                    color: result.ok ? Colors.green : theme.colorScheme.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(result.message)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isBusy ? null : _test,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: _isBusy
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Test'),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: _save,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  child: Text(widget.existingProvider == null ? 'Add' : 'Save'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _presetChip(String id, String label, IconData icon) => ChoiceChip(
        avatar: Icon(icon, size: 18),
        label: Text(label),
        showCheckmark: false,
        selected: _presetId == id,
        onSelected: (_) => _selectPreset(id),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? error,
    String? hint,
    bool obscure = false,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: _showErrors ? error : null,
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onChanged: (_) => setState(() => _testResult = null),
    );
  }
}

/// A searchable list of what the provider offers right now.
class _ModelBrowser extends StatefulWidget {
  final List<String> models;
  final String current;
  const _ModelBrowser({required this.models, required this.current});

  @override
  State<_ModelBrowser> createState() => _ModelBrowserState();
}

class _ModelBrowserState extends State<_ModelBrowser> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = widget.models.where((id) => id.toLowerCase().contains(_query)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            const SheetHandle(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: 'Search ${widget.models.length} models',
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('No matching models'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) => ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                        title: Text(matches[index]),
                        trailing: matches[index] == widget.current ? const Icon(Icons.check) : null,
                        onTap: () => Navigator.pop(context, matches[index]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
