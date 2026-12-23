import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:calorize/utils/macro_calculator.dart';

Future<List<Map<String, dynamic>>> loadCustomMacroPresets() async {
  final saved = (await SharedPreferences.getInstance()).getString('custom_macro_presets');
  if (saved == null) return [];
  try {
    return [for (final preset in json.decode(saved) as List) Map<String, dynamic>.from(preset as Map)];
  } catch (e) {
    debugPrint('Error decoding custom presets: $e');
    return [];
  }
}

/// Built-in diet splits plus the presets the person has saved.
class MacroPresetSheet extends StatefulWidget {
  final int currentCalories;
  final double proteinPct;
  final double carbsPct;
  final double fatPct;
  final Function(int? calories, double proteinPct, double carbsPct, double fatPct) onPresetSelected;

  const MacroPresetSheet({
    super.key,
    required this.currentCalories,
    required this.proteinPct,
    required this.carbsPct,
    required this.fatPct,
    required this.onPresetSelected,
  });

  @override
  State<MacroPresetSheet> createState() => _PresetSheetState();
}

class _PresetSheetState extends State<MacroPresetSheet> {
  List<Map<String, dynamic>> _customPresets = [];

  @override
  void initState() {
    super.initState();
    _loadCustomPresets();
  }

  Future<void> _loadCustomPresets() async {
    final presets = await loadCustomMacroPresets();
    if (mounted) setState(() => _customPresets = presets);
  }

  Future<void> _saveCustomPresets() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('custom_macro_presets', json.encode(_customPresets));
  }

  void _addCurrentAsPreset() {
    final nameController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Preset'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            labelText: 'Preset Name',
            hintText: 'e.g., Summer Shred',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isNotEmpty) {
                setState(() {
                  _customPresets.add({
                    'name': name,
                    'calories': widget.currentCalories,
                    'proteinPercentage': widget.proteinPct,
                    'carbsPercentage': widget.carbsPct,
                    'fatPercentage': widget.fatPct,
                  });
                });
                _saveCustomPresets();
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _renamePreset(int index) {
    final nameController = TextEditingController(text: _customPresets[index]['name']);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Preset'),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(labelText: 'Preset Name'),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isNotEmpty) {
                setState(() {
                  _customPresets[index]['name'] = name;
                });
                _saveCustomPresets();
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _deletePreset(int index) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Preset?'),
        content: Text('Are you sure you want to delete "${_customPresets[index]['name']}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              setState(() {
                _customPresets.removeAt(index);
              });
              _saveCustomPresets();
              Navigator.pop(ctx);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).padding.bottom + 20,
      ),
      decoration: BoxDecoration(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        color: Theme.of(context).colorScheme.surface,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Macro Presets',
                style: TextStyle(fontFamily: 'Inter', fontSize: 20, fontWeight: FontWeight.bold),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _addCurrentAsPreset,
              icon: const Icon(Icons.add),
              label: const Text('Save Current Split as Preset'),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Diet Preferences',
            style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          ...MacroCalculator.diets.map((diet) {
            final ratios = MacroCalculator.getRatiosForDiet(diet);
            final p = ((ratios['protein'] ?? 0.27) * 100).round();
            final c = ((ratios['carbs'] ?? 0.49) * 100).round();
            final f = ((ratios['fat'] ?? 0.24) * 100).round();
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(diet),
              subtitle: Text('P $p% | C $c% | F $f%'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                widget.onPresetSelected(null, p.toDouble(), c.toDouble(), f.toDouble());
                Navigator.pop(context);
              },
            );
          }),
          const SizedBox(height: 16),
          Text(
            'My Custom Presets',
            style: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.bold, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          if (_customPresets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text(
                  'No custom presets saved yet',
                  style: TextStyle(fontFamily: 'Inter', color: Colors.grey, fontSize: 13),
                ),
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _customPresets.length,
                itemBuilder: (context, idx) {
                  final preset = _customPresets[idx];
                  final name = preset['name'] ?? 'Custom';
                  final calories = preset['calories'] ?? 2000;
                  final p = (preset['proteinPercentage'] ?? 27.0).round();
                  final c = (preset['carbsPercentage'] ?? 49.0).round();
                  final f = (preset['fatPercentage'] ?? 24.0).round();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(name),
                    subtitle: Text('$calories kcal (P $p% | C $c% | F $f%)'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit, size: 20),
                          onPressed: () => _renamePreset(idx),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                          onPressed: () => _deletePreset(idx),
                        ),
                      ],
                    ),
                    onTap: () {
                      widget.onPresetSelected(
                        calories,
                        (preset['proteinPercentage'] ?? 27.0).toDouble(),
                        (preset['carbsPercentage'] ?? 49.0).toDouble(),
                        (preset['fatPercentage'] ?? 24.0).toDouble(),
                      );
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
