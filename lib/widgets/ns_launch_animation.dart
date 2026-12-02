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
                    child: _LaunchCurtain(
                      controller: _controller,
                      logoOpacity: _logoOpacity,
                      logoScale: _logoScale,
                      logoTilt: _logoTilt,
                      innerRing: _innerRing,
                      outerRing: _outerRing,
                      wordmark: _wordmark,
                      tagline: _tagline,
                      progress: _progress,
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

/// The painted curtain itself: warm paper backdrop, springy sticker mark, and
/// a staggered wordmark that lands before the hand-over.
class _LaunchCurtain extends StatelessWidget {
  const _LaunchCurtain({
    required this.controller,
    required this.logoOpacity,
    required this.logoScale,
    required this.logoTilt,
    required this.innerRing,
    required this.outerRing,
    required this.wordmark,
    required this.tagline,
    required this.progress,
  });

  final AnimationController controller;
  final Animation<double> logoOpacity;
  final Animation<double> logoScale;
  final Animation<double> logoTilt;
  final Animation<double> innerRing;
  final Animation<double> outerRing;
  final Animation<double> wordmark;
  final Animation<double> tagline;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 1.15,
          colors: [
            Color.lerp(tokens.mint, tokens.background, 0.35)!,
            tokens.background,
          ],
        ),
      ),
      child: _MaybeSafeArea(
        child: AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            return Stack(
              children: [
                _ring(tokens, innerRing.value, 208, 0.32),
                _ring(tokens, outerRing.value, 292, 0.18),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Opacity(
                        opacity: logoOpacity.value,
                        child: Transform.rotate(
                          angle: logoTilt.value,
                          child: Transform.scale(
                            scale: logoScale.value,
                            child: const NsLogo(size: 104, depth: 6),
                          ),
                        ),
                      ),
                      const SizedBox(height: 26),
                      _wordmark(context, tokens),
                      const SizedBox(height: 10),
                      _taglineText(tokens),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(40, 0, 40, 46),
                    child: _progressBar(tokens),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _ring(NsColors tokens, double t, double size, double strength) {
    return Center(
      child: Opacity(
        opacity: (1 - t) * strength,
        child: Transform.scale(
          scale: 0.55 + t * 0.75,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: tokens.accentBright.withValues(alpha: 0.9),
                width: 2.5,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wordmark(BuildContext context, NsColors tokens) {
    return Opacity(
      opacity: wordmark.value,
      child: Transform.translate(
        offset: Offset(0, 14 * (1 - wordmark.value)),
        child: Text(
          'NagarSathi',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 34,
            height: 1.05,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.8,
            color: tokens.heading,
          ),
        ),
      ),
    );
  }

  Widget _taglineText(NsColors tokens) {
    return Opacity(
      opacity: tagline.value,
      child: Text(
        'YOUR CITY, BY YOUR SIDE',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w900,
          color: tokens.accentText,
          letterSpacing: 1.4 + 2.2 * (1 - tagline.value),
        ),
      ),
    );
  }

  Widget _progressBar(NsColors tokens) {
    return Opacity(
      opacity: tagline.value,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Container(
          height: 5,
          color: tokens.surfaceSoft,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.06 + 0.94 * progress.value,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.primaryStrong,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          ),
        ),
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
