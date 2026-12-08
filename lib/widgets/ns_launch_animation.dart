import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'ns_logo.dart';
import 'view_models/ns_launch_animation_view_model.dart';

/// Branded cold-start sequence that plays once over the start screen.
///
/// The real screen is mounted underneath the curtain, so the first frame the
/// citizen sees is the animated mark rather than a bare form, and the hand-over
/// costs no extra route transition.
///
/// Off by default: widget tests build [NagarSathiApp] directly and should reach
/// the start screen immediately. `main()` opts in for real launches.
class NsLaunchAnimation extends StatefulWidget {
  const NsLaunchAnimation({
    super.key,
    required this.child,
    this.enabled = false,
    this.ready = true,
  });

  final Widget child;
  final bool enabled;

  /// When false the curtain holds its final frame instead of lifting, so slow
  /// start-up work (Firebase, a Firestore lookup) happens behind the animation
  /// rather than behind a blank native window.
  final bool ready;

  @override
  State<NsLaunchAnimation> createState() => _NsLaunchAnimationState();
}

class _NsLaunchAnimationState extends State<NsLaunchAnimation>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 1300);
  static const _fadeDuration = Duration(milliseconds: 300);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
  );

  late final Animation<double> _logoOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.2, curve: Curves.easeOut),
  );
  late final Animation<double> _logoScale = Tween<double>(begin: 0.5, end: 1)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.02, 0.56, curve: Curves.elasticOut),
        ),
      );
  late final Animation<double> _logoTilt = Tween<double>(begin: -0.12, end: 0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.02, 0.5, curve: Curves.easeOutBack),
        ),
      );
  late final Animation<double> _innerRing = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.1, 0.72, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _outerRing = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.22, 0.88, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _wordmark = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.3, 0.6, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _tagline = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.46, 0.76, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.12, 0.96, curve: Curves.easeInOutCubic),
  );

  final NsLaunchAnimationViewModel _viewModel = NsLaunchAnimationViewModel();
  bool _started = false;

  @override
  void didUpdateWidget(covariant NsLaunchAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.ready != oldWidget.ready) {
      _viewModel.updateReady(ready: widget.ready);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _viewModel.start();

    if (!widget.enabled) {
      _controller.value = 1;
      _viewModel.skip();
      return;
    }

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      // Keep the branded frame, just without motion.
      _controller.value = 1;
      _viewModel.markFinished(ready: widget.ready);
      return;
    }

    _controller.forward().whenComplete(() {
      if (!mounted) return;
      _viewModel.markFinished(ready: widget.ready);
    });
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _viewModel,
      builder: (context, _) {
        if (!_viewModel.visible) return widget.child;

        // The curtain can be the very root of the app, before any MaterialApp
        // exists, so it brings its own directionality.
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              Positioned.fill(
                child: AbsorbPointer(
                  child: AnimatedOpacity(
                    opacity: _viewModel.exiting ? 0 : 1,
                    duration: _fadeDuration,
                    curve: Curves.easeInOutCubic,
                    onEnd: _viewModel.finishExit,
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, _) => NsSplashCurtain(
                        logoOpacity: _logoOpacity.value,
                        logoScale: _logoScale.value,
                        logoTilt: _logoTilt.value,
                        innerRing: _innerRing.value,
                        outerRing: _outerRing.value,
                        wordmark: _wordmark.value,
                        tagline: _tagline.value,
                        progress: _progress.value,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The curtain's painted surface, shared by the cold-start animation and the
/// process splash so both look like the same screen.
///
/// Every reveal value defaults to the fully-revealed final frame, so a static
/// splash is just `NsSplashCurtain(indeterminate: true, message: …)`. Colours
/// come from [NsColors], so the backdrop gradient, glows and loader follow the
/// light or dark theme.
class NsSplashCurtain extends StatefulWidget {
  const NsSplashCurtain({
    super.key,
    this.logoOpacity = 1,
    this.logoScale = 1,
    this.logoTilt = 0,
    this.innerRing = 1,
    this.outerRing = 1,
    this.wordmark = 1,
    this.tagline = 1,
    this.progress = 1,
    this.indeterminate = false,
    this.message,
    this.subtitle,
    this.status,
  });

  final double logoOpacity;
  final double logoScale;
  final double logoTilt;
  final double innerRing;
  final double outerRing;
  final double wordmark;
  final double tagline;
  final double progress;

  /// A working splash shows a live orbit loader; the launch animation fills its
  /// own progress bar instead.
  final bool indeterminate;

  /// Optional line under the tagline, e.g. "Signing you in".
  final String? message;
  final String? subtitle;

  /// Optional live status, e.g. "Uploading your photos".
  final String? status;

  @override
  State<NsSplashCurtain> createState() => _NsSplashCurtainState();
}

class _NsSplashCurtainState extends State<NsSplashCurtain>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion) _loop.repeat();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  bool get _isDark => NsColors.of(context).background.computeLuminance() < 0.25;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final dark = _isDark;

    // Everything the curtain paints derives from the active token set, so the
    // same gradient reads as morning light in light mode and midnight forest in
    // dark mode.
    final topLeft = dark
        ? Color.lerp(tokens.mint, tokens.surface, 0.55)!
        : Color.lerp(tokens.surface, tokens.mint, 0.7)!;
    final middle = tokens.background;
    final bottomRight = dark
        ? Color.lerp(tokens.background, tokens.primaryStrong, 0.22)!
        : Color.lerp(tokens.mint, tokens.accentBright, 0.16)!;

    return DefaultTextStyle(
      style: TextStyle(
        decoration: TextDecoration.none,
        color: tokens.heading,
        fontSize: 14,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [topLeft, middle, bottomRight],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: _MaybeSafeArea(
          child: ClipRect(
            child: Stack(
              children: [
                // The dark surface stays clean: no blooms, only the gradient
                // and the arcs, so night launches do not glow.
                if (!dark) ...[
                  Positioned(
                    top: -130,
                    right: -90,
                    child: _Glow(
                      size: 400,
                      color: tokens.accentBright.withValues(alpha: 0.3),
                    ),
                  ),
                  Positioned(
                    bottom: -150,
                    left: -120,
                    child: _Glow(
                      size: 440,
                      color: tokens.primaryStrong.withValues(alpha: 0.14),
                    ),
                  ),
                ],
                _ring(tokens, widget.innerRing, 212, 0.4),
                _ring(tokens, widget.outerRing, 300, 0.24),
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _mark(tokens, dark),
                        const SizedBox(height: 26),
                        _wordmarkText(tokens, dark),
                        const SizedBox(height: 12),
                        _taglineText(tokens),
                        if (widget.message != null) ...[
                          const SizedBox(height: 24),
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 240),
                            child: Text(
                              widget.message!,
                              key: ValueKey(widget.message),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 15.5,
                                height: 1.3,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: tokens.heading,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        ],
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 5),
                          Text(
                            widget.subtitle!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                        if (widget.status != null) ...[
                          const SizedBox(height: 14),
                          _StatusChip(label: widget.status!),
                        ],
                        if (widget.indeterminate) ...[
                          const SizedBox(height: 28),
                          _OrbitLoader(tokens: tokens, progress: _loop),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!widget.indeterminate)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(48, 0, 48, 52),
                      child: _progressBar(tokens),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _mark(NsColors tokens, bool dark) {
    return Opacity(
      opacity: widget.logoOpacity,
      child: Transform.rotate(
        angle: widget.logoTilt,
        child: Transform.scale(
          scale: widget.logoScale,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!dark)
                _Glow(
                  size: 250,
                  color: tokens.accentBright.withValues(alpha: 0.26),
                ),
              const NsLogo(size: 104, depth: 6),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ring(NsColors tokens, double t, double size, double strength) {
    // Peak the ring in the middle of its life so it blooms out of the halo
    // instead of starting already visible.
    final alpha = strength * math.sin(math.pi * t.clamp(0.0, 1.0));
    if (alpha <= 0.001) return const SizedBox.shrink();

    return Center(
      child: Transform.scale(
        scale: 0.55 + t * 0.8,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _GradientRingPainter(
              start: tokens.primaryStrong.withValues(alpha: alpha * 0.25),
              end: tokens.accentBright.withValues(alpha: alpha),
              strokeWidth: 2.2,
            ),
          ),
        ),
      ),
    );
  }

  Widget _wordmarkText(NsColors tokens, bool dark) {
    return Opacity(
      opacity: widget.wordmark,
      child: Transform.translate(
        offset: Offset(0, 14 * (1 - widget.wordmark)),
        child: ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? [tokens.heading, tokens.accentBright]
                : [tokens.heading, tokens.primaryStrong],
          ).createShader(rect),
          child: Text(
            'NagarSathi',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 36,
              height: 1.02,
              fontWeight: FontWeight.w900,
              letterSpacing: -1.1,
              color: tokens.heading,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }

  Widget _taglineText(NsColors tokens) {
    return Opacity(
      opacity: widget.tagline,
      child: Text(
        'YOUR CITY, BY YOUR SIDE',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w900,
          color: tokens.accentText,
          letterSpacing: 1.4 + 2.2 * (1 - widget.tagline),
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _progressBar(NsColors tokens) {
    return Opacity(
      opacity: widget.tagline,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: 6,
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: tokens.surfaceSoft.withValues(alpha: 0.9),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: 0.06 + 0.94 * widget.progress,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: LinearGradient(
                        colors: [tokens.primaryStrong, tokens.accentBright],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A soft radial bloom used behind the mark, the corners and as a vignette.
class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0, 1],
          ),
        ),
      ),
    );
  }
}

/// Two counter-rotating gradient arcs: the curtain's "working" animation.
class _OrbitLoader extends StatelessWidget {
  const _OrbitLoader({required this.tokens, required this.progress});

  final NsColors tokens;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: progress,
      builder: (context, _) => SizedBox(
        width: 46,
        height: 46,
        child: CustomPaint(
          painter: _OrbitLoaderPainter(t: progress.value, tokens: tokens),
        ),
      ),
    );
  }
}

class _OrbitLoaderPainter extends CustomPainter {
  _OrbitLoaderPainter({required this.t, required this.tokens});

  final double t;
  final NsColors tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 3;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = tokens.border.withValues(alpha: 0.45);
    canvas.drawCircle(center, radius, track);

    // Long leading arc with the brand gradient sweeping around the ring.
    final head = t * 2 * math.pi;
    const sweep = math.pi * 1.35;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [
          tokens.primaryStrong.withValues(alpha: 0.0),
          tokens.primaryStrong,
          tokens.accentBright,
        ],
        stops: const [0, 0.55, 1],
        transform: GradientRotation(head),
      ).createShader(rect);
    canvas.drawArc(rect, head, sweep, false, arc);

    // A second, shorter arc trailing behind it gives the ring depth.
    final tail = head - math.pi * 0.9;
    final trail = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = tokens.accentText.withValues(alpha: 0.35);
    canvas.drawArc(rect, tail, math.pi * 0.45, false, trail);

    // Bright head so the rotation reads even on a still frame.
    final headAngle = head + sweep;
    final headPoint = Offset(
      center.dx + radius * math.cos(headAngle),
      center.dy + radius * math.sin(headAngle),
    );
    canvas.drawCircle(
      headPoint,
      2.4,
      Paint()..color = tokens.accentBright,
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitLoaderPainter oldDelegate) {
    return oldDelegate.t != t || oldDelegate.tokens != tokens;
  }
}

class _GradientRingPainter extends CustomPainter {
  _GradientRingPainter({
    required this.start,
    required this.end,
    required this.strokeWidth,
  });

  final Color start;
  final Color end;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - strokeWidth / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..shader = SweepGradient(
        colors: [start, end, start.withValues(alpha: 0)],
        stops: const [0, 0.55, 1],
      ).createShader(rect);
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(covariant _GradientRingPainter oldDelegate) {
    return oldDelegate.start != start || oldDelegate.end != end;
  }
}

/// A small theme-aware capsule for the live status line.
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final dark = tokens.background.computeLuminance() < 0.25;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.border.withValues(alpha: 0.9),
          width: 1.1,
        ),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: tokens.shadow.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: tokens.accentText,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: Text(
                label,
                key: ValueKey(label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.1,
                  color: tokens.ink,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Padding for cutouts when a MediaQuery is available; the curtain can render
/// before any MaterialApp exists, where there is none.
class _MaybeSafeArea extends StatelessWidget {
  const _MaybeSafeArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context) == null) return child;
    return SafeArea(child: child);
  }
}
