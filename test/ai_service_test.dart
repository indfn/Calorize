import 'dart:convert';
import 'dart:typed_data';
import 'package:calorize/data/models/ai_provider.dart';
import 'package:calorize/services/ai_presets.dart';
import 'package:calorize/services/ai_routing_service.dart';
import 'package:calorize/utils/food_analysis.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AIProvider _provider(String id, {String? baseUrl, String? apiType}) => AIProvider()
  ..providerId = id
  ..apiType = apiType ?? id
  ..name = id
  ..apiKey = 'secret'
  ..baseUrl = baseUrl ?? AiPreset.byId(id)?.baseUrl
  ..modelId = AiPreset.byId(id)?.defaultModel ?? 'local-model';

const _food = '{"is_food":true,"name":"Açaí bowl","calories":420,'
    '"macros":{"p":8,"c":70.5,"f":12},"micros":{"fiber":9,"sugar":30,"sodium":45}}';

final _image = Uint8List.fromList([1, 2, 3]);

void main() {
  final requests = <http.Request>[];

  void reply(List<(int, Object)> responses) {
    requests.clear();
    AiRoutingService().client = MockClient((request) async {
      requests.add(request);
      final (status, body) = responses[requests.length - 1];
      return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    });
  }

  Future<String> send(AIProvider provider) => AiRoutingService()
      .send(provider, 'prompt', imageBytes: _image, schema: foodAnalysisSchema);

  test('Gemini: key stays out of the URL and thoughts are skipped', () async {
    reply([
      (200, {'candidates': [{'content': {'parts': [{'text': 'hmm', 'thought': true}, {'text': _food}]}}]}),
    ]);
    expect(parseFoodAnalysis(await send(_provider('google'))).foodName, 'Açaí bowl');
    expect('${requests.single.url}', endsWith('/v1beta/models/gemini-helium:generateContent'));
    expect(requests.single.headers['x-goog-api-key'], 'secret');
    expect(jsonDecode(requests.single.body)['generationConfig']['responseMimeType'], 'application/json');
  });

  test('Anthropic: reads the text block after a thinking block', () async {
    reply([
      (200, {'stop_reason': 'end_turn', 'content': [{'type': 'thinking', 'thinking': ''}, {'type': 'text', 'text': _food}]}),
    ]);
    expect(await send(_provider('anthropic')), _food);
    expect(jsonDecode(requests.single.body)['output_config']['format']['type'], 'json_schema');
  });

  test('OpenAI: uses max_completion_tokens; custom servers get max_tokens', () async {
    final ok = (200, {'choices': [{'message': {'content': _food}}]});
    reply([ok]);
    await send(_provider('openai'));
    expect(jsonDecode(requests.single.body), contains('max_completion_tokens'));

    reply([ok]);
    await send(_provider('custom', baseUrl: 'http://nas:11434/v1/chat/completions/', apiType: 'openai'));
    expect('${requests.single.url}', 'http://nas:11434/v1/chat/completions');
    final body = jsonDecode(requests.single.body) as Map;
    expect(body, contains('max_tokens'));
    expect(body, isNot(contains('response_format')));
  });

  test('retries once without optional fields when they are rejected', () async {
    reply([
      (400, {'error': {'message': 'unknown field response_format'}}),
      (200, {'choices': [{'message': {'content': _food}}]}),
    ]);
    expect(await send(_provider('openai')), _food);
    expect(requests, hasLength(2));
    expect(jsonDecode(requests.last.body), isNot(contains('response_format')));
  });

  test('errors are readable and never include the key', () async {
    for (final (status, text) in [(401, 'API key'), (404, 'gpt-6.2-sol'), (429, 'quota'), (503, 'problems')]) {
      reply([(status, {'error': {'message': 'raw'}})]);
      await expectLater(
        send(_provider('openai')),
        throwsA(isA<AiException>().having((e) => '$e', 'message', allOf(contains(text), isNot(contains('secret'))))),
      );
    }
  });

  test('Google Search: photos still work when the tier lacks it, and Test says so', () async {
    final ok = (200, {'candidates': [{'content': {'parts': [{'text': _food}]}}]});
    final denied = (429, {'error': {'message': 'search quota is 0'}});
    final provider = _provider('google')..enableGoogleSearch = true;

    reply([denied, ok]);
    expect(await send(provider), _food);
    expect([for (final r in requests) (jsonDecode(r.body) as Map).containsKey('tools')], [true, false]);

    reply([denied, ok]);
    await expectLater(
      AiRoutingService().testProvider(provider),
      throwsA(isA<AiException>().having((e) => '$e', 'message', contains('does not support Google Search'))),
    );

    reply([ok]);
    await AiRoutingService().testProvider(provider);
    expect(jsonDecode(requests.single.body), contains('tools'));
  });

  test('lists usable models only', () async {
    reply([
      (200, {'models': [
        {'name': 'models/gemini-helium', 'supportedGenerationMethods': ['generateContent']},
        {'name': 'models/gemini-embedding-2', 'supportedGenerationMethods': ['embedContent']},
        {'name': 'models/gemini-4-live', 'supportedGenerationMethods': ['generateContent']},
      ]}),
    ]);
    expect(await AiRoutingService().listModels(_provider('google')), ['gemini-helium']);
  });

  test('offers an upgrade only for the old defaults', () {
    expect(suggestedModelUpgrade(_provider('anthropic')..modelId = 'claude-3-5-sonnet-20241022')?.id, 'claude-sonnet-5-6');
    expect(suggestedModelUpgrade(_provider('openai')..modelId = 'gpt-4o')?.id, 'gpt-6.2-sol');
    expect(suggestedModelUpgrade(_provider('google')..modelId = 'my-pick'), isNull);
    expect(suggestedModelUpgrade(_provider('custom')..modelId = 'gpt-4o'), isNull);
  });

  group('parseFoodAnalysis', () {
    test('tolerates fences, prose and numbers as text', () {
      final log = parseFoodAnalysis('Sure!\n```json\n{"name":"Toast","calories":"180 kcal","macros":{"p":"6g","c":30,"f":null}}\n```');
      expect((log.calories, log.macros.protein, log.macros.fat, log.macros.fiber), (180, 6, 0, 0));
    });

    test('rejects photos without food and unusable replies', () {
      expect(() => parseFoodAnalysis('{"is_food": false}'), throwsA(isA<NotFoodException>()));
      for (final bad in ['no idea', '{"name": ', '{"name":"x"}', '{"macros":{},"name":"x"}']) {
        expect(() => parseFoodAnalysis(bad), throwsFormatException, reason: bad);
      }
    });
  });
}
