import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import 'ns_logo.dart';
import '../viewmodel/ns_launch_animation_view_model.dart';

/// Minimal Apple-style cold-start sequence.
///
/// Clean, efficient animation that plays once over the start screen.
/// The real screen is mounted underneath the curtain, so the first frame
/// is the animated mark rather than a bare form.
///
/// Off by default: widget tests build [NagarSathiApp] directly and should
/// reach the start screen immediately. `main()` opts in for real launches.
class NsLaunchAnimation extends StatefulWidget {
  const NsLaunchAnimation({
    super.key,
    required this.child,
    this.enabled = false,
    this.ready = true,
  });

  final Widget child;
  final bool enabled;

  /// When false the curtain holds its final frame instead of lifting, so
  /// slow start-up work (Firebase, Firestore) happens behind the animation.
  final bool ready;

  @override
  State<NsLaunchAnimation> createState() => _NsLaunchAnimationState();
}

class _NsLaunchAnimationState extends State<NsLaunchAnimation>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 1000);
  static const _fadeDuration = Duration(milliseconds: 240);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
  );

  // Phase 1 (0.0-0.3): Logo scales and fades in
  late final Animation<double> _logoOpacity = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.25, curve: Curves.easeOut),
  );

  late final Animation<double> _logoScale = Tween<double>(begin: 0.8, end: 1.0)
      .animate(
        CurvedAnimation(
          parent: _controller,
          curve: const Interval(0.0, 0.3, curve: Curves.easeOutCubic),
        ),
      );

  // Phase 2 (0.3-0.6): Text reveals
  late final Animation<double> _wordmark = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.3, 0.6, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _tagline = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.4, 0.7, curve: Curves.easeOutCubic),
  );

  // Phase 3 (0.6-1.0): Progress indicator
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.5, 1.0, curve: Curves.easeInOutCubic),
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

/// Minimal splash curtain with clean Apple-style design.
///
/// No glows, no gradients, no decorative elements. Just the logo, text,
/// and a minimal progress indicator.
class NsSplashCurtain extends StatefulWidget {
  const NsSplashCurtain({
    super.key,
    this.logoOpacity = 1,
    this.logoScale = 1,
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
  final double wordmark;
  final double tagline;
  final double progress;

  /// A working splash shows a live orbit loader.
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
    duration: const Duration(milliseconds: 1600),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion && widget.indeterminate) _loop.repeat();
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return DefaultTextStyle(
      style: TextStyle(
        decoration: TextDecoration.none,
        color: tokens.heading,
        fontSize: 14,
      ),
      child: Container(
        color: tokens.background,
        child: _MaybeSafeArea(
          child: ClipRect(
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildMark(tokens),
                        const SizedBox(height: 32),
                        _buildWordmark(tokens),
                        const SizedBox(height: 10),
                        _buildTagline(tokens),
                        if (widget.message != null) ...[
                          const SizedBox(height: 20),
                          _buildMessage(tokens),
                        ],
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 4),
                          _buildSubtitle(tokens),
                        ],
                        if (widget.status != null) ...[
                          const SizedBox(height: 12),
                          _buildStatus(tokens),
                        ],
                        if (widget.indeterminate) ...[
                          const SizedBox(height: 20),
                          _buildLoader(),
                        ],
                      ],
                    ),
                  ),
                ),
                if (!widget.indeterminate)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(48, 0, 48, 48),
                      child: _buildProgressBar(tokens),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMark(NsColors tokens) {
    return Opacity(
      opacity: widget.logoOpacity,
      child: Transform.scale(
        scale: widget.logoScale,
        child: const NsLogo(size: 96, depth: 4),
      ),
    );
  }

  Widget _buildWordmark(NsColors tokens) {
    return Opacity(
      opacity: widget.wordmark,
      child: Transform.translate(
        offset: Offset(0, 12 * (1 - widget.wordmark)),
        child: Text(
          'NagarSathi',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 32,
            height: 1.0,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.8,
            color: tokens.heading,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }

  Widget _buildTagline(NsColors tokens) {
    return Opacity(
      opacity: widget.tagline,
      child: Text(
        'YOUR CITY, BY YOUR SIDE',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: tokens.muted,
          letterSpacing: 1.2,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _buildMessage(NsColors tokens) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Text(
        widget.message!,
        key: ValueKey(widget.message),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          height: 1.3,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: tokens.heading,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }

  Widget _buildSubtitle(NsColors tokens) {
    return Text(
      widget.subtitle!,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12,
        height: 1.3,
        fontWeight: FontWeight.w500,
        color: tokens.muted,
        decoration: TextDecoration.none,
      ),
    );
  }

  Widget _buildStatus(NsColors tokens) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Container(
        key: ValueKey(widget.status),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: tokens.surfaceSoft,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: tokens.border,
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: tokens.accentText,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.status!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoader() {
    return SizedBox(
      width: 40,
      height: 40,
      child: AnimatedBuilder(
        animation: _loop,
        builder: (context, _) => CustomPaint(
          painter: _MinimalLoaderPainter(
            progress: _loop.value,
            color: NsColors.of(context).accentText,
          ),
        ),
      ),
    );
  }

  Widget _buildProgressBar(NsColors tokens) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: tokens.border.withValues(alpha: 0.3),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: 0.1 + 0.9 * widget.progress,
                child: ColoredBox(
                  color: tokens.heading.withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Minimal circular loader with rotating segment.
class _MinimalLoaderPainter extends CustomPainter {
  _MinimalLoaderPainter({
    required this.progress,
    required this.color,
  });

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 2;

    // Track circle
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 0.2),
    );

    // Rotating segment
    final angle = progress * 2 * math.pi;
    const arcLength = math.pi * 1.2; // 216 degrees

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      angle,
      arcLength,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_MinimalLoaderPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// Padding for safe areas when MediaQuery is available.
class _MaybeSafeArea extends StatelessWidget {
  const _MaybeSafeArea({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeOf(context) == null) return child;
    return SafeArea(child: child);
  }
}
