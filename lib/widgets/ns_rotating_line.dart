import 'package:material_ui/material_ui.dart';

import '../viewmodel/ns_rotating_line_view_model.dart';

/// A single line of copy that gently rotates through friendly alternatives.
///
/// It holds still when the platform asks for reduced motion, and each timer is
/// cancelled with the widget so tests never leave a pending timer behind.
class NsRotatingLine extends StatefulWidget {
  const NsRotatingLine({
    super.key,
    required this.lines,
    this.interval = const Duration(seconds: 8),
    this.style,
    this.maxLines = 2,
    this.textAlign = TextAlign.start,
  });

  final List<String> lines;
  final Duration interval;
  final TextStyle? style;
  final int maxLines;
  final TextAlign textAlign;

  @override
  State<NsRotatingLine> createState() => _NsRotatingLineState();
}

class _NsRotatingLineState extends State<NsRotatingLine> {
  late final NsRotatingLineViewModel _viewModel = NsRotatingLineViewModel(
    lines: widget.lines,
    interval: widget.interval,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _viewModel.start(reduceMotion: reduce);
  }

  @override
  void didUpdateWidget(covariant NsRotatingLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    _viewModel.update(lines: widget.lines, interval: widget.interval);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _viewModel,
      builder: (context, _) => _buildContent(),
    );
  }

  Widget _buildContent() {
    if (_viewModel.lines.isEmpty) return const SizedBox.shrink();

    final line = _viewModel.currentLine!;
    final text = Text(
      line,
      key: ValueKey(line),
      maxLines: widget.maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: widget.textAlign,
      style: widget.style,
    );

    if (_viewModel.reduceMotion) return text;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        final offset = Tween<Offset>(
          begin: const Offset(0, 0.2),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: offset, child: child),
        );
      },
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.centerLeft,
        children: [...previousChildren, ?currentChild],
      ),
      child: text,
    );
  }
}
