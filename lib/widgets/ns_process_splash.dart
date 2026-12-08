import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'ns_launch_animation.dart';

/// Full-screen branded "working" curtain shown in place of an in-button spinner.
///
/// It paints the exact same surface as the cold-start splash
/// ([NsSplashCurtain]): the paper backdrop, the sticker mark, the wordmark and
/// the tagline, all from the active light/dark theme. Only the status line and
/// a moving progress bar are extra.
///
/// Drop it into a [Stack] with `Positioned.fill` and drive it with [visible]:
///
/// ```dart
/// Stack(
///   children: [
///     content,
///     Positioned.fill(
///       child: NsProcessSplash(visible: busy, title: 'Sending your report'),
///     ),
///   ],
/// )
/// ```
///
/// It keeps itself on screen for [minimumVisible] even when the work finishes
/// instantly, so a fast request never reads as a flicker, then fades away. While
/// [statuses] holds more than one line they cycle slowly beneath the title.
class NsProcessSplash extends StatefulWidget {
  const NsProcessSplash({
    super.key,
    required this.visible,
    required this.title,
    this.subtitle,
    this.statuses = const <String>[],
    this.minimumVisible = const Duration(milliseconds: 900),
  });

  final bool visible;
  final String title;
  final String? subtitle;

  /// Optional progress lines, e.g. "Uploading your photos".
  final List<String> statuses;

  final Duration minimumVisible;

  @override
  State<NsProcessSplash> createState() => _NsProcessSplashState();
}

class _NsProcessSplashState extends State<NsProcessSplash> {
  static const _fadeOut = Duration(milliseconds: 320);
  static const _statusInterval = Duration(milliseconds: 1500);

  bool _render = false;
  bool _exiting = false;
  DateTime? _shownAt;
  Timer? _hideTimer;
  Timer? _statusTimer;
  int _statusIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.visible) {
      _render = true;
      _shownAt = DateTime.now();
      _startStatusCycle();
    }
  }

  @override
  void didUpdateWidget(covariant NsProcessSplash oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !oldWidget.visible) {
      _show();
    } else if (!widget.visible && oldWidget.visible) {
      _hideAfterMinimum();
    }
    if (widget.visible && widget.statuses.length != oldWidget.statuses.length) {
      _startStatusCycle();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _statusTimer?.cancel();
    super.dispose();
  }

  void _show() {
    _hideTimer?.cancel();
    _shownAt = DateTime.now();
    _exiting = false;
    _startStatusCycle();
    if (!_render) {
      setState(() => _render = true);
    }
  }

  void _startStatusCycle() {
    _statusTimer?.cancel();
    _statusIndex = 0;
    if (widget.statuses.length < 2) return;
    _statusTimer = Timer.periodic(_statusInterval, (_) {
      if (!mounted) return;
      setState(() {
        _statusIndex = (_statusIndex + 1) % widget.statuses.length;
      });
    });
  }

  /// Holds the curtain until [NsProcessSplash.minimumVisible] has passed, then
  /// plays the fade-out and drops out of the tree.
  void _hideAfterMinimum() {
    _statusTimer?.cancel();
    final shownAt = _shownAt;
    var remaining = Duration.zero;
    if (shownAt != null) {
      remaining = widget.minimumVisible - DateTime.now().difference(shownAt);
    }
    if (remaining.isNegative) remaining = Duration.zero;

    _hideTimer?.cancel();
    _hideTimer = Timer(remaining, () {
      if (!mounted) return;
      setState(() => _exiting = true);
      _hideTimer = Timer(_fadeOut, () {
        if (!mounted) return;
        setState(() {
          _render = false;
          _exiting = false;
        });
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_render) return const SizedBox.shrink();

    final status = widget.statuses.isEmpty
        ? null
        : widget.statuses[_statusIndex % widget.statuses.length];

    return AbsorbPointer(
      child: AnimatedOpacity(
        opacity: _exiting ? 0 : 1,
        duration: _fadeOut,
        curve: Curves.easeInOutCubic,
        child: SizedBox.expand(
          key: const Key('ns-process-splash'),
          child: NsSplashCurtain(
            indeterminate: true,
            message: widget.title,
            subtitle: widget.subtitle,
            status: status,
          ),
        ),
      ),
    );
  }
}

/// A [child] page with [NsProcessSplash] layered over it, for screens that do
/// not already own a Stack.
class NsSplashHost extends StatelessWidget {
  const NsSplashHost({
    super.key,
    required this.visible,
    required this.title,
    required this.child,
    this.subtitle,
    this.statuses = const <String>[],
  });

  final bool visible;
  final String title;
  final String? subtitle;
  final List<String> statuses;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        Positioned.fill(
          child: NsProcessSplash(
            visible: visible,
            title: title,
            subtitle: subtitle,
            statuses: statuses,
          ),
        ),
      ],
    );
  }
}
