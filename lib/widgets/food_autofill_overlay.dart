import 'package:flutter/material.dart';
import 'package:isar/isar.dart';
import 'package:calorize/data/models/food_log.dart';

class FoodAutofillOverlay extends StatelessWidget {
  final List<FoodLog> suggestions;
  final ValueChanged<FoodLog> onSelected;

  const FoodAutofillOverlay({super.key, required this.suggestions, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 232),
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 6),
            shrinkWrap: true,
            itemCount: suggestions.length,
            itemBuilder: (context, index) {
              final food = suggestions[index];
              final brand = food.brandName ?? '';
              // Planned meals have not been saved to the diary yet.
              final isPlanned = food.id == Isar.autoIncrement;
              return InkWell(
                onTap: () => onSelected(food),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    spacing: 12,
                    children: [
                      Expanded(
                        child: Text(
                          brand.isEmpty ? food.foodName : '${food.foodName}, $brand',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge,
                        ),
                      ),
                      if (isPlanned)
                        Icon(Icons.calendar_today_outlined, size: 16, color: muted, semanticLabel: 'Planned'),
                      Text('${food.calories}', style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
