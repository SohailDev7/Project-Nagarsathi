import 'package:material_ui/material_ui.dart';

/// Owns the press feedback and derived colours for the primary CTA.
class NsPrimaryButtonViewModel extends ChangeNotifier {
  NsPrimaryButtonViewModel({
    required this.isLoading,
    required this.onPressed,
    required this.color,
    this.gradientColors,
    this.foregroundColor,
  });

  bool isLoading;
  VoidCallback? onPressed;

  /// Null means "use the theme primary colour", which differs in dark mode.
  Color? color;
  List<Color>? gradientColors;
  Color? foregroundColor;

  bool _pressed = false;

  bool get pressed => _pressed;

  bool get canTap => !isLoading && onPressed != null;

  /// Defaults to a subtle top-left highlight over the accent colour.
  List<Color> get colors {
    final base = color ?? Colors.transparent;
    return gradientColors ?? [Color.lerp(base, Colors.white, 0.08)!, base];
  }

  void update({
    required bool isLoading,
    required VoidCallback? onPressed,
    required Color? color,
    required List<Color>? gradientColors,
    required Color? foregroundColor,
  }) {
    if (this.isLoading == isLoading &&
        this.onPressed == onPressed &&
        this.color == color &&
        this.gradientColors == gradientColors &&
        this.foregroundColor == foregroundColor) {
      return;
    }
    this.isLoading = isLoading;
    this.onPressed = onPressed;
    this.color = color;
    this.gradientColors = gradientColors;
    this.foregroundColor = foregroundColor;
    if (isLoading) _pressed = false;
    notifyListeners();
  }

  void press() => _setPressed(true);

  void release() => _setPressed(false);

  void _setPressed(bool value) {
    if (_pressed == value) return;
    _pressed = value;
    notifyListeners();
  }
}
