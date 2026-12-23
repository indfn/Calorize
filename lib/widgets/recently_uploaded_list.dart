import 'dart:async';
import 'package:flutter/material.dart';
import 'package:calorize/services/database_service.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/widgets/food_edit_sheet.dart';
import 'package:calorize/widgets/food_thumbnail.dart';

class RecentlyUploadedList extends StatefulWidget {
  const RecentlyUploadedList({super.key});

  @override
  State<RecentlyUploadedList> createState() => _RecentlyUploadedListState();
}

class _RecentlyUploadedListState extends State<RecentlyUploadedList> {
  List<FoodLog> _recentLogs = [];
  bool _isLoading = true;
  bool _isExpanded = true;

  late final StreamSubscription<List<FoodLog>> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = DatabaseService().watchLatestFoodLogs().listen((logs) {
      setState(() {
        _recentLogs = logs;
        _isLoading = false;
      });
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        // Collapsible Header
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: InkWell(
            onTap: () {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            },
            child: Row(
              children: [
                Text(
                  'Recent meals',
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).textTheme.bodyLarge?.color,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _isExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                  color: Theme.of(context).disabledColor,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        
        if (_isExpanded)
          if (_recentLogs.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  children: [
                    Icon(Icons.no_food, size: 48, color: Theme.of(context).disabledColor),
                    const SizedBox(height: 8),
                    Text(
                      'No recent meals',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: Theme.of(context).textTheme.bodyMedium?.color,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 24),
              itemCount: _recentLogs.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final log = _recentLogs[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (context) => FoodEditSheet(initialLog: log),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).cardTheme.color,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Theme.of(context).shadowColor.withValues(alpha: 0.05),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        FoodThumbnail(log.thumbnail),
                        const SizedBox(width: 16),
                        // Food Name
                        Expanded(
                          child: Text(
                            log.foodName,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context).textTheme.bodyLarge?.color,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Calories
                        Text(
                          '${log.calories} kcal',
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Theme.of(context).textTheme.bodyMedium?.color,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
      ],
    );
  }
}
