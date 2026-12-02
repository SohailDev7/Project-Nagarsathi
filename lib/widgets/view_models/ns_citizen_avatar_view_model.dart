import 'package:material_ui/material_ui.dart';

import '../../models/citizen_avatar.dart';

/// Computes the avatar's proportional geometry and gradient.
class NsCitizenAvatarViewModel {
  const NsCitizenAvatarViewModel({
    required this.size,
    required this.color,
  });

  final double size;
  final CitizenAvatarColor color;

  double get inner => size - (size >= 60 ? 8 : 4);

  double get badgeSize => size * 0.3;

  double get borderWidth => size >= 60 ? 3 : 2;

  double get fontSize => inner * 0.36;

  double get shadowBlur => size * 0.12;

  Offset get shadowOffset => Offset(0, size * 0.04);

  LinearGradient get gradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      color.background,
      Color.lerp(color.background, Colors.black, 0.2)!,
    ],
  );
}
