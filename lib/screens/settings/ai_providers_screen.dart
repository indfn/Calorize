import 'package:flutter/material.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/services/ai_routing_service.dart';
import 'package:calorize/data/models/ai_provider.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/widgets/ai_provider_form.dart';
import 'package:calorize/services/ai_presets.dart';
import 'package:calorize/widgets/section_card.dart';

class AiProvidersScreen extends StatefulWidget {
  const AiProvidersScreen({super.key});

  @override
  State<AiProvidersScreen> createState() => _AiProvidersScreenState();
}

class _AiProvidersScreenState extends State<AiProvidersScreen> {
  List<AIProvider> _providers = [];
  bool _roundRobin = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProviders();
  }

  Future<void> _loadProviders() async {
    final profile = await DatabaseService().getUserProfile();
    if (mounted) {
      setState(() {
        _providers = profile?.aiProviders?.toList() ?? [];
        _roundRobin = profile?.aiRoutingMode == 'round_robin';
        _isLoading = false;
      });
    }
  }

  Future<void> _saveProviders() async {
    try {
      await DatabaseService().saveAiProviders(_providers);
      await AiRoutingService().loadSettings();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to save providers: $e')),
        );
      }
    }
  }

  Future<void> _saveRoutingMode(bool roundRobin) async {
    final profile = await DatabaseService().getUserProfile();
    if (profile != null) {
      final isar = DatabaseService().isar;
      await isar.writeTxn(() async {
        profile.aiRoutingMode = roundRobin ? 'round_robin' : null;
        await isar.userProfiles.put(profile);
      });
    }
    if (mounted) setState(() => _roundRobin = roundRobin);
    await AiRoutingService().loadSettings();
  }

  Future<void> _addProvider() async {
    final result = await showModalBottomSheet<AIProvider>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const AiProviderForm(),
    );

    if (result != null) {
      setState(() => _providers.add(result));
      await _saveProviders();
    }
  }

  Future<void> _editProvider(int index) async {
    final result = await showModalBottomSheet<AIProvider>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => AiProviderForm(
        existingProvider: _providers[index],
      ),
    );

    if (result != null) {
      setState(() => _providers[index] = result);
      await _saveProviders();
    }
  }

  Future<void> _deleteProvider(int index) async {
    final removed = _providers[index];
    setState(() => _providers.removeAt(index));
    await _saveProviders();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${removed.name ?? 'provider'}'),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted) return;
            setState(() => _providers.insert(index.clamp(0, _providers.length), removed));
            _saveProviders();
          },
        ),
      ));
  }

  Future<void> _upgradeModel(int index, String modelId) async {
    setState(() => _providers[index].modelId = modelId);
    await _saveProviders();
  }

  Future<void> _toggleProvider(int index, bool value) async {
    setState(() => _providers[index].isEnabled = value);
    await _saveProviders();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI providers')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.viewPaddingOf(context).bottom + 32),
              children: [
                SectionCard(
                  children: [
                    if (_providers.isNotEmpty) _buildProviderList(),
                    if (_providers.length < 10)
                      SettingsRow(
                        icon: Icons.add,
                        label: 'Add provider',
                        onTap: _addProvider,
                      ),
                  ],
                ),
                if (_providers.length >= 2) ...[
                  const SizedBox(height: 24),
                  SectionCard(
                    title: 'Order',
                    padding: const EdgeInsets.all(16),
                    children: [
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Top to bottom')),
                          ButtonSegment(value: true, label: Text('Take turns')),
                        ],
                        selected: {_roundRobin},
                        onSelectionChanged: (selection) => _saveRoutingMode(selection.first),
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildProviderList() {
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: _providers.length,
      onReorderItem: (oldIndex, newIndex) {
        setState(() => _providers.insert(newIndex, _providers.removeAt(oldIndex)));
        _saveProviders();
      },
      itemBuilder: (context, index) => _buildProviderTile(_providers[index], index),
    );
  }

  Widget _buildProviderTile(AIProvider provider, int index) {
    final theme = Theme.of(context);
    final upgrade = suggestedModelUpgrade(provider);

    return Material(
      key: ObjectKey(provider),
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => _editProvider(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  if (_providers.length > 1)
                    ReorderableDragStartListener(
                      index: index,
                      child: SizedBox.square(
                        dimension: 48,
                        child: Icon(Icons.drag_indicator, color: theme.colorScheme.outline),
                      ),
                    )
                  else
                    const SizedBox(width: 16),
                  Icon(AiPreset.byId(provider.providerId)?.icon ?? Icons.build_outlined),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          provider.name ?? provider.providerId ?? 'Provider',
                          style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          provider.modelId ?? 'No model chosen',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: provider.isEnabled ?? true,
                    onChanged: (value) => _toggleProvider(index, value),
                  ),
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Options for ${provider.name ?? 'provider'}',
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: () => _editProvider(index), child: const Text('Edit')),
                      PopupMenuItem(value: () => _deleteProvider(index), child: const Text('Remove')),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (upgrade != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 8),
                child: TextButton.icon(
                  onPressed: () => _upgradeModel(index, upgrade.id),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  label: Text('Update to ${upgrade.label}'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
