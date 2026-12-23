import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:calorize/data/models/ai_provider.dart';
import 'package:calorize/services/database_service.dart';

/// A provider failure, worded for the person using the app.
class AiException implements Exception {
  final String message;
  final int? statusCode;
  const AiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

typedef _AiRequest = ({
  Uri uri,
  Map<String, String> headers,
  Map<String, dynamic> body,

  /// Body fields older or third-party models may reject. Dropped on a 400.
  Map<String, dynamic> optional,
});

class AiRoutingService {
  static final AiRoutingService _instance = AiRoutingService._internal();
  factory AiRoutingService() => _instance;
  AiRoutingService._internal();

  static const _timeout = Duration(seconds: 90);

  // Room for models that think before answering; the answer itself is short.
  static const _maxOutputTokens = 8192;

  @visibleForTesting
  http.Client client = http.Client();

  int _currentIndex = 0;
  bool _roundRobin = false;

  Future<void> loadSettings() async {
    final profile = await DatabaseService().getUserProfile();
    _roundRobin = profile?.aiRoutingMode == 'round_robin';
    // Do not reset _currentIndex here so round robin persists across image requests
  }

  AIProvider? getNextProvider(List<AIProvider> providers, {int attempt = 0}) {
    final enabled = providers.where((p) => p.isEnabled == true).toList();
    if (enabled.isEmpty) return null;

    if (_roundRobin) {
      return enabled[(_currentIndex + attempt) % enabled.length];
    } else {
      return enabled[attempt % enabled.length];
    }
  }

  void advanceRoundRobin(int attemptsMade, int totalEnabled) {
    if (_roundRobin && totalEnabled > 0) {
      _currentIndex = (_currentIndex + attemptsMade) % totalEnabled;
    }
  }

  /// Sends [prompt], with an optional image, and returns the model's reply.
  /// [schema] is a JSON Schema for the reply, used where it is supported.
  /// With [strictSearch], a rejected Google Search is an error, not a retry.
  Future<String> send(
    AIProvider provider,
    String prompt, {
    Uint8List? imageBytes,
    String mimeType = 'image/jpeg',
    Map<String, dynamic>? schema,
    bool strictSearch = false,
  }) async {
    final image = imageBytes == null ? null : base64Encode(imageBytes);
    // Custom servers differ too much to assume they support schemas.
    final useSchema = provider.providerId == 'custom' ? null : schema;

    switch (provider.apiType) {
      case 'google':
        Future<String> ask({required bool search}) async => _geminiText(await _post(
              provider,
              _geminiRequest(provider, prompt, image, mimeType, useSchema, search),
            ));
        if (provider.enableGoogleSearch != true) return ask(search: false);
        try {
          return await ask(search: true);
        } on AiException catch (e) {
          // Some API tiers have no search quota. The photo can still be read.
          if (strictSearch || !const {400, 403, 429}.contains(e.statusCode)) rethrow;
          return ask(search: false);
        }
      case 'anthropic':
        return _anthropicText(await _post(
          provider,
          _anthropicRequest(provider, prompt, image, mimeType, useSchema),
        ));
      default:
        final json = await _post(
          provider,
          _openAiRequest(provider, prompt, image, mimeType, useSchema),
        );
        // Some custom endpoints answer in the Anthropic shape.
        return json['choices'] == null && json['content'] is List
            ? _anthropicText(json)
            : _openAiText(json);
    }
  }

  /// Confirms the key, address and model all work, using a tiny request.
  Future<void> testProvider(AIProvider provider) async {
    const prompt = 'Reply with the single word OK.';
    try {
      await send(provider, prompt, strictSearch: true);
    } on AiException {
      if (provider.apiType != 'google' || provider.enableGoogleSearch != true) rethrow;
      // Works without search? Then search is what this key cannot use.
      await send(provider, prompt);
      throw const AiException('Your API tier does not support Google Search with this model. Turn it off.');
    }
  }

  /// Model IDs the provider currently offers to this key.
  Future<List<String>> listModels(AIProvider provider) async {
    final isGoogle = provider.apiType == 'google';
    final query = switch (provider.apiType) {
      'google' => '?pageSize=1000',
      'anthropic' => '?limit=1000',
      _ => '',
    };
    final uri = Uri.parse('${_root(provider.baseUrl)}/models$query');
    final json = await _run(
      provider,
      () => client.get(uri, headers: _headers(provider)),
    );

    final entries = json[isGoogle ? 'models' : 'data'];
    if (entries is! List) {
      throw const AiException('This provider does not list its models. Enter the model ID by hand.');
    }
    final ids = <String>{
      for (final entry in entries.whereType<Map<String, dynamic>>())
        if (!isGoogle || _generatesContent(entry))
          ('${entry[isGoogle ? 'name' : 'id'] ?? ''}').replaceFirst(RegExp('^models/'), ''),
    }..removeWhere((id) => id.isEmpty || _notForPhotos.hasMatch(id));
    return ids.toList()..sort();
  }

  static bool _generatesContent(Map<String, dynamic> model) {
    final methods = model['supportedGenerationMethods'];
    return methods is! List || methods.contains('generateContent');
  }

  static final _notForPhotos = RegExp(
    r'embed|tts|whisper|transcri|realtime|audio|moderation|dall-e|image|speech|translate|(^|-)live(-|$)',
    caseSensitive: false,
  );

  // Requests

  static const _endpoints = ['/chat/completions', '/messages'];

  /// The API root, also accepting an address pasted with the endpoint on it.
  static String _root(String? baseUrl) {
    var url = (baseUrl ?? '').trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    for (final endpoint in _endpoints) {
      if (url.endsWith(endpoint)) return url.substring(0, url.length - endpoint.length);
    }
    return url.replaceFirst(RegExp(r'/models/[^/]+:generateContent$'), '');
  }

  static Map<String, String> _headers(AIProvider provider) {
    final key = provider.apiKey?.trim() ?? '';
    return {
      'Content-Type': 'application/json',
      if (provider.apiType == 'anthropic') 'anthropic-version': '2023-06-01',
      if (key.isNotEmpty)
        ...switch (provider.apiType) {
          'google' => {'x-goog-api-key': key},
          'anthropic' => {'x-api-key': key},
          _ => {'Authorization': 'Bearer $key'},
        },
    };
  }

  _AiRequest _geminiRequest(
    AIProvider provider, String prompt, String? image, String mimeType, Map<String, dynamic>? schema,
    bool search,
  ) {
    return (
      uri: Uri.parse('${_root(provider.baseUrl)}/models/${provider.modelId}:generateContent'),
      headers: _headers(provider),
      body: {
        'contents': [
          {
            'role': 'user',
            'parts': [
              if (image != null) {'inline_data': {'mime_type': mimeType, 'data': image}},
              {'text': prompt},
            ],
          },
        ],
        if (search) 'tools': [{'google_search': <String, dynamic>{}}],
      },
      optional: {
        if (schema != null)
          'generationConfig': {
            'responseMimeType': 'application/json',
            'responseJsonSchema': schema,
          },
      },
    );
  }

  _AiRequest _openAiRequest(
    AIProvider provider, String prompt, String? image, String mimeType, Map<String, dynamic>? schema,
  ) {
    final isCustom = provider.providerId == 'custom';
    return (
      uri: Uri.parse('${_root(provider.baseUrl)}/chat/completions'),
      headers: _headers(provider),
      body: {
        'model': provider.modelId,
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': prompt},
              if (image != null)
                {'type': 'image_url', 'image_url': {'url': 'data:$mimeType;base64,$image'}},
            ],
          },
        ],
      },
      optional: {
        // OpenAI replaced max_tokens; most compatible servers still expect it.
        isCustom ? 'max_tokens' : 'max_completion_tokens': _maxOutputTokens,
        if (schema != null)
          'response_format': {
            'type': 'json_schema',
            'json_schema': {'name': 'food_analysis', 'strict': true, 'schema': schema},
          },
      },
    );
  }

  _AiRequest _anthropicRequest(
    AIProvider provider, String prompt, String? image, String mimeType, Map<String, dynamic>? schema,
  ) {
    return (
      uri: Uri.parse('${_root(provider.baseUrl)}/messages'),
      headers: _headers(provider),
      body: {
        'model': provider.modelId,
        'max_tokens': _maxOutputTokens,
        'messages': [
          {
            'role': 'user',
            'content': [
              if (image != null)
                {
                  'type': 'image',
                  'source': {'type': 'base64', 'media_type': mimeType, 'data': image},
                },
              {'type': 'text', 'text': prompt},
            ],
          },
        ],
      },
      optional: {
        if (schema != null)
          'output_config': {
            'format': {'type': 'json_schema', 'schema': schema},
          },
      },
    );
  }

  Future<Map<String, dynamic>> _post(AIProvider provider, _AiRequest request) async {
    Future<Map<String, dynamic>> attempt(Map<String, dynamic> body) => _run(
          provider,
          () => client.post(request.uri, headers: request.headers, body: jsonEncode(body)),
        );

    try {
      return await attempt({...request.body, ...request.optional});
    } on AiException catch (e) {
      if (e.statusCode != 400 || request.optional.isEmpty) rethrow;
      return attempt(request.body);
    }
  }

  Future<Map<String, dynamic>> _run(
    AIProvider provider,
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(_timeout);
    } on TimeoutException {
      throw const AiException('Took too long to answer. Try again or pick a faster model.');
    } on http.ClientException {
      throw const AiException('Could not connect. Check your internet connection and the base URL.');
    }

    // Providers omit the charset, which would make http assume Latin-1.
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      json = null;
    }

    if (response.statusCode != 200) {
      throw AiException(
        _describeError(response.statusCode, json, provider),
        statusCode: response.statusCode,
      );
    }
    if (json is! Map<String, dynamic>) {
      throw const AiException('Sent an unexpected reply. Check the base URL and API type.');
    }
    return json;
  }

  static String _describeError(int status, Object? json, AIProvider provider) {
    final error = json is Map ? json['error'] : null;
    final raw = error is Map ? error['message'] : error;
    var detail = raw is String ? raw.trim() : '';
    if (detail.length > 200) detail = '${detail.substring(0, 200)}…';

    return switch (status) {
      400 when detail.toLowerCase().contains('api key') =>
        'The API key was rejected. Check that it is correct and active.',
      401 || 403 => 'The API key was rejected. Check that it is correct and active.',
      404 => 'Model "${provider.modelId}" was not found. Pick another model.',
      402 => 'The account is out of credit.',
      413 => 'The photo is too large for this provider.',
      429 => 'Rate limit or quota reached. Try again in a little while.',
      >= 500 => 'The provider is having problems right now ($status). Try again soon.',
      _ => detail.isEmpty ? 'Request failed ($status).' : 'Request failed ($status): $detail',
    };
  }

  // Replies

  static String _geminiText(Map<String, dynamic> json) {
    final candidates = json['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const AiException('Declined to answer this request.');
    }
    final parts = candidates.first['content']?['parts'];
    return _requireText([
      if (parts is List)
        for (final part in parts)
          if (part is Map && part['thought'] != true && part['text'] is String) part['text'] as String,
    ].join());
  }

  static String _openAiText(Map<String, dynamic> json) {
    final choices = json['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const AiException('Sent an unexpected reply. Check the base URL and API type.');
    }
    final message = choices.first['message'];
    if (message is! Map) return _requireText('');
    if (message['refusal'] is String) throw const AiException('Declined to answer this request.');
    final content = message['content'];
    return _requireText(content is List
        ? [for (final part in content) if (part is Map && part['text'] is String) part['text']].join()
        : content is String ? content : '');
  }

  static String _anthropicText(Map<String, dynamic> json) {
    switch (json['stop_reason']) {
      case 'refusal':
        throw const AiException('Declined to answer this request.');
      case 'schema_enforcement_failed':
        throw const AiException('Sent an incomplete answer. Try again.');
    }
    // Thinking blocks come first, so pick out the text blocks.
    final content = json['content'];
    return _requireText([
      if (content is List)
        for (final block in content)
          if (block is Map && block['type'] == 'text' && block['text'] is String) block['text'] as String,
    ].join());
  }

  static String _requireText(String text) {
    if (text.trim().isEmpty) throw const AiException('Sent an empty answer. Try again.');
    return text;
  }
}
