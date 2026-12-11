import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

/// One particle in the confetti burst.
class NsConfettiPiece {
  const NsConfettiPiece({
    required this.startX,
    required this.startY,
    required this.angle,
    required this.speed,
    required this.width,
    required this.height,
    required this.rotation,
    required this.spin,
    required this.phase,
    required this.color,
    required this.circle,
  });

  final double startX;
  final double startY;
  final double angle;
  final double speed;
  final double width;
  final double height;
  final double rotation;
  final double spin;
  final double phase;
  final Color color;
  final bool circle;
}

/// Generates the deterministic particle layout for [NsConfetti].
class NsConfettiViewModel {
  NsConfettiViewModel({this.pieces = 46});

  final int pieces;

  static const colors = [
    AppColors.primary,
    AppColors.primaryLight,
    AppColors.sun,
    AppColors.sky,
    AppColors.blush,
    AppColors.forest,
    Colors.white,
  ];

  late final List<NsConfettiPiece> particles = _buildPieces();

  List<NsConfettiPiece> _buildPieces() {
    final random = math.Random(21);
    return List.generate(pieces, (index) {
      return NsConfettiPiece(
        startX: 0.5 + (random.nextDouble() - 0.5) * 0.18,
        startY: 0.44 + (random.nextDouble() - 0.5) * 0.08,
        angle: -math.pi / 2 + (random.nextDouble() - 0.5) * 2.3,
        speed: 0.55 + random.nextDouble() * 0.75,
        width: 7 + random.nextDouble() * 7,
        height: 10 + random.nextDouble() * 10,
        rotation: random.nextDouble() * math.pi,
        spin: (random.nextDouble() - 0.5) * 14,
        phase: random.nextDouble() * math.pi * 2,
        color: colors[index % colors.length],
        circle: index % 4 == 0,
      );
    });
  }
}
