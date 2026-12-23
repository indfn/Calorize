import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/services/food_thumbnails.dart';
import 'package:isar/isar.dart';

/// Points [DatabaseService] at a real, empty database in a temp folder.
Future<void> openTestDatabase() async {
  final config = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync());
  final libs = (config['packages'] as List).firstWhere((p) => p['name'] == 'isar_flutter_libs');
  final root = Uri.parse(libs['rootUri'] as String).toFilePath();
  await Isar.initializeIsarCore(
    libraries: {
      Abi.linuxX64: '$root/linux/libisar.so',
      Abi.macosX64: '$root/macos/libisar.dylib',
      Abi.macosArm64: '$root/macos/libisar.dylib',
      Abi.windowsX64: '$root/windows/isar.dll',
    },
  );
  final directory = Directory.systemTemp.createTempSync('calorize_test').path;
  await FoodThumbnails.init(directory);
  DatabaseService().isar = await Isar.open(
    DatabaseService.schemas,
    directory: directory,
  );
}

Future<void> closeTestDatabase() => DatabaseService().isar.close(deleteFromDisk: true);
