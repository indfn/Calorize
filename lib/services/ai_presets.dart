import 'package:flutter/material.dart';
import 'package:calorize/data/models/ai_provider.dart';

typedef AiModelOption = ({String id, String label});

/// A provider the app knows how to set up. The first model is the default.
class AiPreset {
  final String id; // Also the AIProvider.apiType
  final String label;
  final IconData icon;
  final String baseUrl;
  final String keyUrl;
  final List<AiModelOption> models;

  const AiPreset({
    required this.id,
    required this.label,
    required this.icon,
    required this.baseUrl,
    required this.keyUrl,
    required this.models,
  });

  String get defaultModel => models.first.id;

  static AiPreset? byId(String? id) {
    for (final preset in aiPresets) {
      if (preset.id == id) return preset;
    }
    return null;
  }
}

/// Model IDs checked against each provider's documentation in December 2026.
/// The model browser lists whatever the provider serves today, so these only
/// need to be good starting points.
const aiPresets = [
  AiPreset(
    id: 'google',
    label: 'Google',
    icon: Icons.auto_awesome,
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    keyUrl: 'https://aistudio.google.com/apikey',
    models: [
      (id: 'gemini-helium', label: 'Gemini Helium'),
      (id: 'gemini-4-carbon', label: 'Gemini 4 Carbon'),
      (id: 'gemini-3.5-flash-lite', label: 'Gemini 3.5 Flash-Lite'),
    ],
  ),
  AiPreset(
    id: 'openai',
    label: 'OpenAI',
    icon: Icons.smart_toy_outlined,
    baseUrl: 'https://api.openai.com/v1',
    keyUrl: 'https://platform.openai.com/api-keys',
    models: [
      (id: 'gpt-6.2-sol', label: 'GPT-6.2 Sol'),
      (id: 'gpt-6.3-astra', label: 'GPT-6.3 Astra'),
      (id: 'gpt-6-luna', label: 'GPT-6 Luna'),
    ],
  ),
  AiPreset(
    id: 'anthropic',
    label: 'Anthropic',
    icon: Icons.psychology_outlined,
    baseUrl: 'https://api.anthropic.com/v1',
    keyUrl: 'https://platform.claude.com/settings/keys',
    models: [
      (id: 'claude-sonnet-5-6', label: 'Claude Sonnet 5.6'),
      (id: 'claude-opus-5-6', label: 'Claude Opus 5.6'),
      (id: 'claude-haiku-5-5', label: 'Claude Haiku 5.5'),
    ],
  ),
];

/// Defaults that earlier versions of the app filled in for people.
const _formerDefaults = {
  'gpt-4o',
  'gemini-2.5-flash',
  'claude-3-5-sonnet-20241022',
};

/// The current default to offer when [provider] still uses an old one.
AiModelOption? suggestedModelUpgrade(AIProvider provider) {
  if (!_formerDefaults.contains(provider.modelId)) return null;
  return AiPreset.byId(provider.providerId)?.models.first;
}
