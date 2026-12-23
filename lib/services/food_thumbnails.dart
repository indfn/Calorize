import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Tiny pictures of photographed food, shown next to diary entries. Entries of
/// the same food share one file.
class FoodThumbnails {
  static const _size = 160; // Sharp at 48 dp on the densest screens
  static const _channel = MethodChannel('com.calorize.app/images');
  static final _validName = RegExp(r'^\d+\.webp$');

  static late Directory _directory;

  static Future<void> init(String appDirectory) async {
    _directory = Directory('$appDirectory/food_thumbnails');
    await _directory.create(recursive: true);
  }

  static File? file(String? name) =>
      name != null && _validName.hasMatch(name) ? File('${_directory.path}/$name') : null;

  /// A small square WebP cut from the middle of [photo], or null if that fails.
  static Future<Uint8List?> create(Uint8List photo) async {
    try {
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(photo),
        getTargetSize: (width, height) => width < height
            ? const ui.TargetImageSize(width: _size)
            : const ui.TargetImageSize(height: _size),
      );
      final image = (await codec.getNextFrame()).image;
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImage(
        image,
        ui.Offset((_size - image.width) / 2, (_size - image.height) / 2),
        ui.Paint(),
      );
      final square = await recorder.endRecording().toImage(_size, _size);
      final pixels = await square.toByteData();
      image.dispose();
      square.dispose();
      return await _channel.invokeMethod<Uint8List>('encodeWebp', {
        'pixels': pixels!.buffer.asUint8List(),
        'size': _size,
      });
    } catch (e) {
      debugPrint('Could not make a thumbnail: $e');
      return null;
    }
  }

  /// Stores [webp] and returns its name, or null if it could not be written.
  static Future<String?> save(Uint8List webp, {String? name}) async {
    name ??= '${DateTime.now().microsecondsSinceEpoch}.webp';
    try {
      final target = file(name);
      await target?.writeAsBytes(webp, flush: true);
      return target == null ? null : name;
    } on FileSystemException catch (e) {
      debugPrint('Could not save a thumbnail: $e');
      return null;
    }
  }

  static Future<void> delete(String name) async {
    try {
      await file(name)?.delete();
    } on FileSystemException catch (e) {
      debugPrint('Could not delete a thumbnail: $e');
    }
  }

  static Future<void> deleteAll() async {
    if (await _directory.exists()) await _directory.delete(recursive: true);
    await _directory.create(recursive: true);
  }
}
