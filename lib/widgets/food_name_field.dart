import 'dart:async';
import 'package:flutter/material.dart';
import 'package:calorize/data/models/food_log.dart';
import 'package:calorize/widgets/food_autofill_overlay.dart';

/// A food name field that suggests known foods as you type.
class FoodNameField extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration decoration;
  final FormFieldValidator<String>? validator;
  final ValueChanged<FoodLog> onSelected;

  /// Called with the typed text, or an empty string when the field is empty.
  final Future<List<FoodLog>> Function(String query) search;

  const FoodNameField({
    super.key,
    required this.controller,
    required this.decoration,
    this.validator,
    required this.onSelected,
    required this.search,
  });

  @override
  State<FoodNameField> createState() => _FoodNameFieldState();
}

class _FoodNameFieldState extends State<FoodNameField> {
  final _fieldKey = GlobalKey();
  final _focusNode = FocusNode();
  final _layerLink = LayerLink();
  final _overlay = OverlayPortalController();
  Timer? _debounce;
  List<FoodLog> _suggestions = [];

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focusNode.hasFocus) {
      _hide();
    } else if (widget.controller.text.trim().isEmpty) {
      _search('');
    }
  }

  void _hide() {
    _debounce?.cancel();
    _overlay.hide();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () => _search(text.trim()));
  }

  Future<void> _search(String text) async {
    try {
      final results = await widget.search(text);
      if (!mounted || widget.controller.text.trim() != text) return;
      setState(() => _suggestions = results);
      results.isNotEmpty && _focusNode.hasFocus ? _overlay.show() : _overlay.hide();
    } catch (e) {
      debugPrint('Food search failed: $e');
    }
  }

  void _select(FoodLog food) {
    _hide();
    widget.onSelected(food);
    _focusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (_) {
        final width = (_fieldKey.currentContext?.findRenderObject() as RenderBox?)?.size.width;
        if (width == null) return const SizedBox.shrink();
        return Stack(
          children: [
            GestureDetector(
              onTap: _focusNode.unfocus,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.expand(),
            ),
            CompositedTransformFollower(
              link: _layerLink,
              targetAnchor: Alignment.bottomLeft,
              child: SizedBox(
                width: width,
                child: FoodAutofillOverlay(suggestions: _suggestions, onSelected: _select),
              ),
            ),
          ],
        );
      },
      child: CompositedTransformTarget(
        link: _layerLink,
        child: TextFormField(
          key: _fieldKey,
          controller: widget.controller,
          focusNode: _focusNode,
          textCapitalization: TextCapitalization.sentences,
          decoration: widget.decoration,
          validator: widget.validator,
          onChanged: _onChanged,
        ),
      ),
    );
  }
}
