import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ns_mascot.dart';

/// Sathi with a gentle vertical float and a focus halo.
///
/// The float is a slow sine bob that loops without a break, so the character
/// stays alive while the citizen reads or types, and it holds a still frame
/// when reduced motion is requested. When a form field is focused a soft halo
/// fades in behind the mascot, tying the character to whatever is being typed.
class NsFloatingMascot extends StatefulWidget {
  const NsFloatingMascot({
    super.key,
    this.size = 88,
    this.mood = NsMascotMood.idle,
    this.look = Offset.zero,
    this.wave = false,
    this.focused = false,
    this.lift = 4,
  });

  final double size;
  final NsMascotMood mood;
  final Offset look;
  final bool wave;
  final bool focused;

  /// How far, in logical pixels, the mascot rises at the top of its bob.
  final double lift;

  @override
  State<NsFloatingMascot> createState() => _NsFloatingMascotState();
}

class _NsFloatingMascotState extends State<NsFloatingMascot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );
  bool _started = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (!_started) {
      _started = true;
      _reduceMotion = reduce;
      if (reduce) {
        _float.value = 0.5;
      } else {
        _float.repeat();
      }
      return;
    }

    if (reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    if (reduce) {
      _float.stop();
      _float.value = 0.5;
    } else {
      _float.repeat();
    }
  }

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final haloColor = Theme.of(context).colorScheme.primary;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned(
            left: -widget.size * 0.28,
            right: -widget.size * 0.28,
            top: -widget.size * 0.22,
            bottom: -widget.size * 0.16,
            child: IgnorePointer(
              child: AnimatedScale(
                scale: widget.focused ? 1 : 0.82,
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: widget.focused ? 1 : 0,
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOut,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          haloColor.withValues(alpha: 0.34),
                          haloColor.withValues(alpha: 0),
                        ],
                        stops: const [0.4, 1],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: _float,
            builder: (context, child) {
              final lift = math.sin(_float.value * math.pi) * widget.lift;
              return Transform.translate(
                offset: Offset(0, -lift),
                child: child,
              );
            },
            child: NsMascot(
              size: widget.size,
              mood: widget.mood,
              look: widget.look,
              wave: widget.wave,
            ),
          ),
        ],
      ),
    );
  }
}
