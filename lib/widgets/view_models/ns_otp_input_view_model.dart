import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Owns the six OTP boxes, their focus traversal and the parent controller
/// synchronisation. Rendering, tokens and error styling stay in the view.
class NsOtpInputViewModel extends ChangeNotifier {
  NsOtpInputViewModel({
    required TextEditingController controller,
    required this.length,
    this.onCompleted,
    this.onChanged,
  }) : _controller = controller {
    _boxControllers = List.generate(length, (_) => TextEditingController());
    _focusNodes = List.generate(
      length,
      (index) => FocusNode(
        onKeyEvent: (node, event) => _handleKeyEvent(index, event),
      ),
    );

    _syncFromParent();
    _controller.addListener(_syncFromParent);
    for (var i = 0; i < length; i++) {
      final index = i;
      _focusNodes[index].addListener(() {
        if (_disposed) return;
        final focused = _focusNodes[index].hasFocus
            ? index
            : _focusNodes.indexWhere((node) => node.hasFocus);
        if (_focusedIndex == focused) return;
        _focusedIndex = focused;
        notifyListeners();
      });
    }
  }

  final int length;
  final ValueChanged<String>? onCompleted;
  final ValueChanged<String>? onChanged;

  late final List<TextEditingController> _boxControllers;
  late final List<FocusNode> _focusNodes;
  late TextEditingController _controller;

  bool _syncing = false;
  bool _disposed = false;
  int _focusedIndex = -1;

  List<TextEditingController> get boxControllers => _boxControllers;

  List<FocusNode> get focusNodes => _focusNodes;

  int get focusedIndex => _focusedIndex;

  bool isFilled(int index) => _boxControllers[index].text.isNotEmpty;

  void attachController(TextEditingController controller) {
    if (identical(_controller, controller)) return;
    _controller.removeListener(_syncFromParent);
    _controller = controller;
    _controller.addListener(_syncFromParent);
    _syncFromParent();
  }

  void handleChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');

    if (digits.length > 1) {
      // Handle pasting an entire code into any box.
      final clipped = digits.substring(
        0,
        digits.length.clamp(0, length),
      );
      for (var i = 0; i < length; i++) {
        _boxControllers[i].text = i < clipped.length ? clipped[i] : '';
      }
      final nextFocus = clipped.length.clamp(0, length - 1);
      if (clipped.length >= length) {
        _focusNodes[length - 1].unfocus();
      } else {
        _focusNodes[nextFocus].requestFocus();
      }
      HapticFeedback.selectionClick();
      _commitToParent();
      notifyListeners();
      return;
    }

    if (digits.isEmpty) {
      _boxControllers[index].clear();
      _commitToParent();
      notifyListeners();
      return;
    }

    _boxControllers[index].value = TextEditingValue(
      text: digits,
      selection: const TextSelection.collapsed(offset: 1),
    );
    HapticFeedback.selectionClick();
    if (index < length - 1) {
      _focusNodes[index + 1].requestFocus();
    } else {
      _focusNodes[index].unfocus();
    }
    _commitToParent();
    notifyListeners();
  }

  void _syncFromParent() {
    if (_syncing || _disposed) return;
    final digits = _controller.text.replaceAll(RegExp(r'\D'), '');
    var changed = false;
    for (var i = 0; i < length; i++) {
      final ch = i < digits.length ? digits[i] : '';
      if (_boxControllers[i].text != ch) {
        _boxControllers[i].text = ch;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  void _commitToParent() {
    _syncing = true;
    final combined = _boxControllers.map((c) => c.text).join();
    _controller.value = TextEditingValue(
      text: combined,
      selection: TextSelection.collapsed(offset: combined.length),
    );
    _syncing = false;
    onChanged?.call(combined);
    if (combined.length == length) onCompleted?.call(combined);
  }

  KeyEventResult _handleKeyEvent(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _boxControllers[index].text.isEmpty &&
        index > 0) {
      _boxControllers[index - 1].clear();
      _focusNodes[index - 1].requestFocus();
      _commitToParent();
      notifyListeners();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _disposed = true;
    _controller.removeListener(_syncFromParent);
    for (final controller in _boxControllers) {
      controller.dispose();
    }
    for (final node in _focusNodes) {
      node.dispose();
    }
    super.dispose();
  }
}
