import 'dart:convert';
import 'package:calorize/data/models/food_log.dart';

/// The photo has no food in it, so asking another provider would not help.
class NotFoodException implements Exception {
  @override
  String toString() => "That photo doesn't seem to show any food. Try another one.";
}

const _number = {'type': 'number'};

const foodAnalysisSchema = {
  'type': 'object',
  'properties': {
    'is_food': {'type': 'boolean'},
    'name': {'type': 'string'},
    'calories': {'type': 'integer'},
    'macros': {
      'type': 'object',
      'properties': {'p': _number, 'c': _number, 'f': _number},
      'required': ['p', 'c', 'f'],
      'additionalProperties': false,
    },
    'micros': {
      'type': 'object',
      'properties': {'fiber': _number, 'sugar': _number, 'sodium': _number},
      'required': ['fiber', 'sugar', 'sodium'],
      'additionalProperties': false,
    },
  },
  'required': ['is_food', 'name', 'calories', 'macros', 'micros'],
  'additionalProperties': false,
};

String buildFoodPrompt(String userContext, {bool canSearch = false}) {
  final context = userContext.trim();
  return '''
Estimate the nutrition of the food or drink in this photo for a calorie diary.
${context.isEmpty ? '' : '''

The person who took the photo added this note. Trust it over the photo for ingredients, amounts and brands:
<note>
$context
</note>
'''}
How to estimate:
- Cover everything that will be eaten. For a mixed plate, judge each item separately and return the combined total.
- Judge portions from plates, cutlery, packaging and hands. If the size is unclear, assume one standard serving.
- Include cooking oil, dressing and sauces when they are visible or normal for the dish.
- If a nutrition label is readable, use its numbers for the amount shown.
- Calories should agree with the macros (4 kcal per g protein and carbs, 9 per g fat, 7 per g alcohol).
${canSearch ? '- For branded or restaurant food, look up the published nutrition values.\n' : ''}
Reply with one JSON object and nothing else:
{"is_food": true, "name": "short specific name", "calories": 0, "macros": {"p": 0, "c": 0, "f": 0}, "micros": {"fiber": 0, "sugar": 0, "sodium": 0}}

p, c, f, fiber and sugar are grams, sodium is milligrams, calories is a whole number of kcal. If there is nothing to eat or drink in the photo, set is_food to false and every number to 0.
''';
}

/// Reads a model reply, tolerating code fences and prose around the JSON.
FoodLog parseFoodAnalysis(String reply) {
  final start = reply.indexOf('{');
  final end = reply.lastIndexOf('}');
  if (start < 0 || end < start) {
    throw const FormatException('The reply was not in the expected format.');
  }

  final Object? data;
  try {
    data = jsonDecode(reply.substring(start, end + 1));
  } on FormatException {
    throw const FormatException('The reply was not in the expected format.');
  }
  if (data is! Map) {
    throw const FormatException('The reply was not in the expected format.');
  }
  if (data['is_food'] == false) throw NotFoodException();

  final macros = data['macros'];
  final calories = _toNumber(data['calories']);
  if (macros is! Map || calories == null) {
    throw const FormatException('The reply was missing nutrition values.');
  }
  final micros = data['micros'] is Map ? data['micros'] as Map : const {};
  final name = data['name'];

  return FoodLog()
    ..foodName = name is String && name.trim().isNotEmpty ? name.trim() : 'Unknown Food'
    ..calories = calories.round()
    ..timestamp = DateTime.now()
    ..macros = (Macros()
      ..protein = _toNumber(macros['p']) ?? 0
      ..carbs = _toNumber(macros['c']) ?? 0
      ..fat = _toNumber(macros['f']) ?? 0
      ..fiber = _toNumber(micros['fiber']) ?? 0
      ..sugar = _toNumber(micros['sugar']) ?? 0
      ..sodium = _toNumber(micros['sodium']) ?? 0);
}

/// Accepts 12, 12.5, "12" and "12g"; models without schema support vary.
double? _toNumber(Object? value) {
  final parsed = switch (value) {
    num n => n.toDouble(),
    String s => double.tryParse(RegExp(r'\d+(\.\d+)?').stringMatch(s) ?? ''),
    _ => null,
  };
  if (parsed == null || !parsed.isFinite) return null;
  return parsed < 0 ? 0 : parsed;
}
