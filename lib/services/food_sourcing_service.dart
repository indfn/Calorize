import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:openfoodfacts/openfoodfacts.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/services/ai_routing_service.dart';
import 'package:calorize/services/food_thumbnails.dart';
import 'package:calorize/utils/food_analysis.dart';

class FoodSourcingService {
  /// Picks a photo scaled for analysis. Full camera resolution uploads slowly
  /// and can exceed provider limits without improving the estimate.
  static Future<File?> pickPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1568,
      maxHeight: 1568,
      imageQuality: 85,
    );
    if (picked == null) return null;
    final photo = File(picked.path);
    await deleteFullSizeCopy(photo);
    return photo;
  }

  /// The picker leaves the full-size gallery image beside its scaled copy, as
  /// `<folder>/photo.jpg` next to `scaled_photo.jpg`.
  @visibleForTesting
  static Future<void> deleteFullSizeCopy(File scaled) async {
    final name = scaled.uri.pathSegments.last;
    if (!name.startsWith('scaled_')) return;
    try {
      await for (final folder in scaled.parent.list()) {
        if (folder is! Directory) continue;
        final original = File('${folder.path}/${name.substring('scaled_'.length)}');
        if (await original.exists()) await original.delete();
      }
    } on FileSystemException catch (e) {
      debugPrint('Could not delete the full-size photo: $e');
    }
  }

  Future<FoodLog?> getProductByBarcode(String code) async {
    try {
      final configuration = ProductQueryConfiguration(
        code,
        language: OpenFoodFactsLanguage.ENGLISH,
        fields: [
          ProductField.NAME,
          ProductField.BRANDS,
          ProductField.NUTRIMENTS,
          ProductField.SERVING_SIZE,
          ProductField.SERVING_QUANTITY,
        ],
        version: ProductQueryVersion.v3,
      );

      final result = await OpenFoodAPIClient.getProductV3(configuration);

      if (result.product != null) {
        final product = result.product!;
        final nutriments = product.nutriments;
        
        double servingFactor = 1.0;

        if (product.servingQuantity != null && product.servingQuantity! > 0) {
          servingFactor = product.servingQuantity! / 100.0;
        }

        return FoodLog()
          ..foodName = product.productName ?? 'Unknown Food'
          ..brandName = product.brands
          ..calories = ((nutriments?.getValue(Nutrient.energyKCal, PerSize.serving) ?? 
                         (nutriments?.getValue(Nutrient.energyKCal, PerSize.oneHundredGrams) ?? 0) * servingFactor)).round()
          ..macros = Macros()
          ..macros.protein = (nutriments?.getValue(Nutrient.proteins, PerSize.serving) ?? 
                              (nutriments?.getValue(Nutrient.proteins, PerSize.oneHundredGrams) ?? 0) * servingFactor)
          ..macros.carbs = (nutriments?.getValue(Nutrient.carbohydrates, PerSize.serving) ?? 
                            (nutriments?.getValue(Nutrient.carbohydrates, PerSize.oneHundredGrams) ?? 0) * servingFactor)
          ..macros.fat = (nutriments?.getValue(Nutrient.fat, PerSize.serving) ?? 
                          (nutriments?.getValue(Nutrient.fat, PerSize.oneHundredGrams) ?? 0) * servingFactor)
          ..macros.fiber = (nutriments?.getValue(Nutrient.fiber, PerSize.serving) ?? 
                            (nutriments?.getValue(Nutrient.fiber, PerSize.oneHundredGrams) ?? 0) * servingFactor)
          ..macros.sugar = (nutriments?.getValue(Nutrient.sugars, PerSize.serving) ?? 
                            (nutriments?.getValue(Nutrient.sugars, PerSize.oneHundredGrams) ?? 0) * servingFactor)
          ..macros.sodium = (nutriments?.getValue(Nutrient.sodium, PerSize.serving) ?? 
                             (nutriments?.getValue(Nutrient.sodium, PerSize.oneHundredGrams) ?? 0) * servingFactor) * 1000;
      }
    } catch (e) {
      debugPrint('Error fetching product: $e');
    }
    return null;
  }

  Future<FoodLog?> analyzeImage(
    File image,
    String userContext, {
    void Function(String status)? onStatusChanged,
  }) async {
    final profile = await DatabaseService().getUserProfile();
    final providers = profile?.aiProviders ?? [];

    final enabled = providers.where((p) => p.isEnabled == true).toList();
    if (enabled.isEmpty) {
      throw const AiException('No AI providers configured. Add one in Settings.');
    }

    await AiRoutingService().loadSettings();

    final imageBytes = await image.readAsBytes();
    final mimeType = _detectMimeType(imageBytes);
    final errors = <String>[];

    for (int attempt = 0; attempt < enabled.length; attempt++) {
      final provider = AiRoutingService().getNextProvider(providers, attempt: attempt);
      if (provider == null) continue;
      final name = provider.name ?? provider.providerId ?? 'AI provider';

      onStatusChanged?.call('${attempt == 0 ? 'Analyzing' : 'Trying again'} with $name\n${provider.modelId}');

      try {
        final reply = await AiRoutingService().send(
          provider,
          buildFoodPrompt(
            userContext,
            canSearch: provider.apiType == 'google' && provider.enableGoogleSearch == true,
          ),
          imageBytes: imageBytes,
          mimeType: mimeType,
          schema: foodAnalysisSchema,
        );
        final log = parseFoodAnalysis(reply);
        AiRoutingService().advanceRoundRobin(attempt + 1, enabled.length);
        return log..newThumbnail = await FoodThumbnails.create(imageBytes);
      } on NotFoodException {
        rethrow;
      } on FormatException catch (e) {
        errors.add('$name: ${e.message}');
      } on AiException catch (e) {
        errors.add('$name: $e');
      }
      debugPrint('AI provider failed: ${errors.last}');
    }

    throw AiException(errors.join('\n'));
  }

  String _detectMimeType(Uint8List bytes) {
    if (bytes.length >= 8) {
      if (bytes[0] == 0xFF && bytes[1] == 0xD8) return 'image/jpeg';
      if (bytes[0] == 0x89 && bytes[1] == 0x50) return 'image/png';
      if (bytes[0] == 0x47 && bytes[1] == 0x49) return 'image/gif';
      if (bytes[0] == 0x52 && bytes[1] == 0x49) return 'image/webp';
    }
    return 'image/jpeg';
  }
}
