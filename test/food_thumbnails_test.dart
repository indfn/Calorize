import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/data/models/planned_meal.dart';
import 'package:calorize/data/models/user_profile.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/services/food_sourcing_service.dart';
import 'package:calorize/services/food_thumbnails.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = DatabaseService();
  final photo = Uint8List.fromList([1, 2, 3]);

  setUp(openTestDatabase);
  tearDown(closeTestDatabase);

  FoodLog food(String name, {String? brand, Uint8List? photo}) => FoodLog()
    ..foodName = name
    ..brandName = brand
    ..calories = 100
    ..timestamp = DateTime.now()
    ..macros = Macros()
    ..newThumbnail = photo;

  Future<FoodLog> add(FoodLog log) async {
    await db.addFoodLog(log);
    return log;
  }

  bool exists(FoodLog log) => FoodThumbnails.file(log.thumbnail)!.existsSync();

  test('the same food shares one file until its last entry is deleted', () async {
    final first = await add(food('Pasta', photo: photo));
    final again = await add(food(' pasta '));
    expect(again.thumbnail, isNotNull);
    expect(again.thumbnail, first.thumbnail);
    expect((await add(food('Pasta', brand: 'Barilla'))).thumbnail, isNull);
    expect((await add(food('Rice'))).thumbnail, isNull);

    await db.deleteFoodLog(first.id);
    expect(exists(again), isTrue);
    await db.deleteFoodLog(again.id);
    expect(exists(again), isFalse);
  });

  test('planned meals reuse the photo and a new photo wins', () async {
    final old = await add(food('Oats', photo: photo));
    await db.logPlannedMeal(PlannedMeal()
      ..id = 7
      ..name = 'Breakfast'
      ..foods = 'Oats'
      ..calories = 300);
    final logged = (await db.getAllFoodLogs()).firstWhere((l) => l.plannedMealId == 7);
    expect(logged.thumbnail, old.thumbnail);
    expect((await add(food('Oats', photo: photo))).thumbnail, isNot(old.thumbnail));
  });

  test('photos survive export, reset and import', () async {
    await db.isar.writeTxn(() => db.isar.userProfiles.put(UserProfile()));
    final log = await add(food('Curry', photo: photo));
    await add(food('Curry'));
    final json = await db.exportFoodLogsAsJson();
    expect((jsonDecode(json) as Map)['thumbnails'], hasLength(1));

    await db.resetAllData();
    expect(exists(log), isFalse);
    await db.importFoodLogsFromJson(json);
    expect(FoodThumbnails.file(log.thumbnail)!.readAsBytesSync(), photo);
    expect((await db.getAllFoodLogs()).map((l) => l.thumbnail).toSet(), {log.thumbnail});
  });

  test('an imported file cannot write outside the thumbnail folder', () async {
    expect(await FoodThumbnails.save(photo, name: '../default.isar'), isNull);
    expect(FoodThumbnails.file('../../1.webp'), isNull);
  });

  test('deletes the full-size gallery copy and keeps the scaled photo', () async {
    final cache = Directory.systemTemp.createTempSync('calorize_cache');
    final original = File('${cache.path}/uuid/1.jpg')..createSync(recursive: true);
    final other = File('${cache.path}/uuid/2.jpg')..createSync();
    final scaled = File('${cache.path}/scaled_1.jpg')..createSync();
    await FoodSourcingService.deleteFullSizeCopy(scaled);
    expect([original, other, scaled].map((f) => f.existsSync()), [false, true, true]);
    cache.deleteSync(recursive: true);
  });

  test('crops the middle of a wide photo to a small square', () async {
    // Red, green and blue thirds: only the green middle should remain.
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (final (i, color) in const [ui.Color(0xFFFF0000), ui.Color(0xFF00FF00), ui.Color(0xFF0000FF)].indexed) {
      canvas.drawRect(ui.Rect.fromLTWH(i * 400, 0, 400, 400), ui.Paint()..color = color);
    }
    final image = await recorder.endRecording().toImage(1200, 400);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();

    late Map<Object?, Object?> sent;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('com.calorize.app/images');
    messenger.setMockMethodCallHandler(channel, (call) async {
      sent = call.arguments as Map;
      return photo;
    });
    expect(await FoodThumbnails.create(png), photo);
    final pixels = sent['pixels'] as Uint8List;
    expect((sent['size'], pixels.length), (160, 160 * 160 * 4));
    for (final x in [3, 80, 156]) {
      final at = (80 * 160 + x) * 4;
      expect(pixels.sublist(at, at + 4), [0, 255, 0, 255]);
    }

    messenger.setMockMethodCallHandler(channel, null);
    expect(await FoodThumbnails.create(png), isNull); // No encoder: keep the icon.
    expect(await FoodThumbnails.create(photo), isNull); // Not an image.
  });
}
