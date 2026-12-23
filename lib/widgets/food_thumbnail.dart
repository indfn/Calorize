import 'package:flutter/material.dart';
import 'package:calorize/services/food_thumbnails.dart';

/// The photo a food was logged with, or a utensils icon if there is none.
class FoodThumbnail extends StatelessWidget {
  final String? name;
  final double size;

  const FoodThumbnail(this.name, {super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = Icon(Icons.restaurant_rounded, size: size / 2, color: scheme.onSurfaceVariant);
    final file = FoodThumbnails.file(name);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, shape: BoxShape.circle),
      child: file == null
          ? icon
          : Image.file(
              file,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => icon,
            ),
    );
  }
}
