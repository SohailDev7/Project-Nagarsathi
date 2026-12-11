import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_speech_bubble_view_model.dart';

export '../viewmodel/ns_speech_bubble_view_model.dart' show NsSpeechTone;

/// A chunky sticker-style speech bubble for Sathi.
///
/// The bubble pops in once, animates between messages and can cycle through a
/// list of friendly lines. The little speaker label keeps the mascot's voice
/// distinct from the rest of the screen copy.
class NsSpeechBubble extends StatefulWidget {
  const NsSpeechBubble({
    super.key,
    required this.messages,
    this.speaker = 'Sathi',
    this.tailOnRight = true,
    this.tone = NsSpeechTone.neutral,
    this.cycle = false,
    this.cycleInterval = const Duration(seconds: 9),
    this.animate = true,
    this.maxLines,
    this.typewriter = false,
  });

  final List<String> messages;
  final String speaker;
  final bool tailOnRight;
  final NsSpeechTone tone;

  /// When true and there is more than one message, the bubble rotates through
  /// them. Contextual messages should stay on [cycle] = false.
  final bool cycle;
  final Duration cycleInterval;
  final bool animate;

  /// Clamps the message to this many lines, ellipsising the rest. Set it when
  /// the bubble sits in a fixed-size box so a long line cannot overflow.
  final int? maxLines;

  /// Reveals each new message one character at a time, like Sathi typing it
  /// out. Skipped when the platform asks for reduced motion.
  final bool typewriter;

  @override
  State<NsSpeechBubble> createState() => _NsSpeechBubbleState();
}

class _NsSpeechBubbleState extends State<NsSpeechBubble> {
  late final NsSpeechBubbleViewModel _viewModel = NsSpeechBubbleViewModel(
    messages: widget.messages,
    cycle: widget.cycle,
    cycleInterval: widget.cycleInterval,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _viewModel.start(reduceMotion: reduce);
  }

  @override
  void didUpdateWidget(covariant NsSpeechBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    _viewModel.update(
      messages: widget.messages,
      cycle: widget.cycle,
      cycleInterval: widget.cycleInterval,
    );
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
      builder: (context, _) => _buildView(context),
    );
  }

  Widget _buildView(BuildContext context) {
    final tokens = NsColors.of(context);
    final style = _BubbleTone.of(
      widget.tone,
      tokens,
      Theme.of(context).brightness,
    );
    final message = _viewModel.currentMessage;

    final content = _buildContent(context, tokens, style, message);
    if (!widget.animate || _viewModel.reduceMotion) return content;

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.94, end: 1.0),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) {
          return Transform.scale(
            scale: value,
            alignment: widget.tailOnRight
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: child,
          );
        },
        child: content,
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    NsColors tokens,
    _BubbleTone style,
    String message,
  ) {
    final radius = BorderRadius.only(
      topLeft: Radius.circular(widget.tailOnRight ? 16 : 5),
      topRight: Radius.circular(widget.tailOnRight ? 5 : 16),
      bottomLeft: const Radius.circular(16),
      bottomRight: const Radius.circular(16),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(13, 9, 13, 11),
          decoration: BoxDecoration(
            color: style.background,
            borderRadius: radius,
            border: Border.all(color: style.border, width: 1.3),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                offset: const Offset(0, 4),
                blurRadius: 12,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.speaker.isNotEmpty) ...[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: style.dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      widget.speaker.toUpperCase(),
                      style: TextStyle(
                        fontSize: 9.5,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                        color: style.label,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              AnimatedSwitcher(
                duration: _viewModel.reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) {
                  final offset = Tween<Offset>(
                    begin: const Offset(0, 0.18),
                    end: Offset.zero,
                  ).animate(animation);
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: offset, child: child),
                  );
                },
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: AlignmentDirectional.topStart,
                  children: [...previousChildren, ?currentChild],
                ),
                child: widget.typewriter
                    ? _TypewriterMessage(
                        key: ValueKey(message),
                        text: message,
                        maxLines: widget.maxLines,
                        instant: _viewModel.reduceMotion,
                        caretColor: style.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.32,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      )
                    : Text(
                        message,
                        key: ValueKey(message),
                        maxLines: widget.maxLines,
                        overflow: widget.maxLines == null
                            ? null
                            : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.32,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
              ),
            ],
          ),
        ),
        Positioned(
          right: widget.tailOnRight ? -5 : null,
          left: widget.tailOnRight ? null : -5,
          top: widget.speaker.isEmpty ? 10 : 16,
          child: Transform.rotate(
            angle: 0.785,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: style.background,
                border: widget.tailOnRight
                    ? Border(
                        top: BorderSide(color: style.border, width: 1.3),
                        right: BorderSide(color: style.border, width: 1.3),
                      )
                    : Border(
                        left: BorderSide(color: style.border, width: 1.3),
                        bottom: BorderSide(color: style.border, width: 1.3),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Reveals [text] one character at a time behind a small caret.
class _TypewriterMessage extends StatefulWidget {
  const _TypewriterMessage({
    super.key,
    required this.text,
    required this.style,
    required this.caretColor,
    required this.instant,
    this.maxLines,
  });

  final String text;
  final TextStyle style;
  final Color caretColor;

  /// When true the whole message shows at once, with no caret.
  final bool instant;
  final int? maxLines;

  @override
  State<_TypewriterMessage> createState() => _TypewriterMessageState();
}

class _TypewriterMessageState extends State<_TypewriterMessage>
    with SingleTickerProviderStateMixin {
  static const _perCharacter = Duration(milliseconds: 20);

  late final List<String> _characters = widget.text.characters.toList();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _perCharacter * _characters.length.clamp(1, 80),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.instant) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final shown = _controller.value >= 1
            ? _characters.length
            : (_characters.length * _controller.value).floor();
        final typing = shown < _characters.length;

        return Text.rich(
          TextSpan(
            children: [
              TextSpan(text: _characters.take(shown).join()),
              if (typing)
                TextSpan(
                  text: '|',
                  style: widget.style.copyWith(color: widget.caretColor),
                ),
            ],
          ),
          maxLines: widget.maxLines,
          overflow: widget.maxLines == null ? null : TextOverflow.ellipsis,
          style: widget.style,
        );
      },
    );
  }
}

class _BubbleTone {
  const _BubbleTone({
    required this.background,
    required this.border,
    required this.dot,
    required this.label,
  });

  final Color background;
  final Color border;
  final Color dot;
  final Color label;

  factory _BubbleTone.of(
    NsSpeechTone tone,
    NsColors tokens,
    Brightness brightness,
  ) {
    switch (tone) {
      case NsSpeechTone.success:
        return _BubbleTone(
          background: Color.alphaBlend(
            tokens.accentBright.withValues(alpha: 0.1),
            tokens.surface,
          ),
          border: tokens.accentBright.withValues(alpha: 0.55),
          dot: tokens.accentBright,
          label: tokens.accentText,
        );
      case NsSpeechTone.error:
        return _BubbleTone(
          background: Color.alphaBlend(
            tokens.errorBorder.withValues(alpha: 0.1),
            tokens.surface,
          ),
          border: tokens.errorBorder.withValues(alpha: 0.7),
          dot: tokens.errorBorder,
          label: brightness == Brightness.dark
              ? tokens.errorBorder
              : AppColors.errorDark,
        );
      case NsSpeechTone.info:
        return _BubbleTone(
          background: Color.alphaBlend(
            AppColors.sky.withValues(alpha: 0.08),
            tokens.surface,
          ),
          border: tokens.border,
          dot: AppColors.sky,
          label: tokens.accentText,
        );
      case NsSpeechTone.neutral:
        return _BubbleTone(
          background: tokens.surface,
          border: tokens.border,
          dot: tokens.accentBright,
          label: tokens.accentText,
        );
    }
  }
}
