import 'dart:async';
import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Waveform player for the citizen's voice note (US-25).
///
/// The officer gets a scrubbable waveform, a play/pause toggle and a 1.5x
/// speed switch, so a short note can be judged in one listen without calling
/// the citizen back.
class NsVoiceNotePlayer extends StatefulWidget {
  const NsVoiceNotePlayer({
    super.key,
    required this.url,
    this.duration,
    this.waveform = const [],
    this.initialSpeed = 1,
  });

  /// Delivery URL of the recording.
  final String url;

  /// Length stored with the report; shown until the player reports its own.
  final Duration? duration;

  /// Normalised 0..1 amplitude samples. A stand-in pattern is drawn when the
  /// report did not store a waveform.
  final List<double> waveform;

  /// Speed applied when the note opens; the toggle flips between 1x and 1.5x.
  final double initialSpeed;

  @override
  State<NsVoiceNotePlayer> createState() => _NsVoiceNotePlayerState();
}

class _NsVoiceNotePlayerState extends State<NsVoiceNotePlayer> {
  late final AudioPlayer _player;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  Duration _position = Duration.zero;
  Duration _total = Duration.zero;
  bool _ready = false;
  bool _playing = false;
  String? _error;
  late double _speed;

  @override
  void initState() {
    super.initState();
    _speed = widget.initialSpeed;
    _total = widget.duration ?? Duration.zero;
    _player = AudioPlayer();

    _subscriptions.add(
      _player.positionStream.listen((position) {
        if (!mounted) return;
        setState(() => _position = position);
      }),
    );
    _subscriptions.add(
      _player.durationStream.listen((duration) {
        if (!mounted || duration == null) return;
        setState(() => _total = duration);
      }),
    );
    _subscriptions.add(
      _player.playerStateStream.listen((state) {
        if (!mounted) return;
        setState(
          () =>
              _playing =
                  state.playing &&
                  state.processingState != ProcessingState.completed,
        );
        if (state.processingState == ProcessingState.completed) {
          _player.pause();
          _player.seek(Duration.zero);
        }
      }),
    );

    _load();
  }

  Future<void> _load() async {
    try {
      final duration = await _player.setUrl(widget.url);
      if (!mounted) return;
      await _player.setSpeed(_speed);
      if (!mounted) return;
      setState(() {
        _ready = true;
        _total = duration ?? _total;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Voice note could not be loaded on this device.';
      });
    }
  }

  Future<void> _togglePlay() async {
    if (!_ready) return;
    if (_playing) {
      await _player.pause();
      return;
    }
    if (_total > Duration.zero && _position >= _total) {
      await _player.seek(Duration.zero);
    }
    await _player.play();
  }

  Future<void> _seekFraction(double fraction) async {
    if (!_ready || _total <= Duration.zero) return;
    final clamped = fraction.clamp(0.0, 1.0);
    final target = Duration(
      milliseconds: (clamped * _total.inMilliseconds).round(),
    );
    setState(() => _position = target);
    await _player.seek(target);
  }

  Future<void> _toggleSpeed() async {
    final next = _speed == 1.5 ? 1.0 : 1.5;
    setState(() => _speed = next);
    if (_ready) await _player.setSpeed(next);
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final progress = _total.inMilliseconds <= 0
        ? 0.0
        : (_position.inMilliseconds / _total.inMilliseconds).clamp(0.0, 1.0);

    return Container(
      key: const Key('case-voice-note'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1.4),
      ),
      child: _error != null
          ? Row(
              children: [
                Icon(Icons.mic_off_rounded, size: 20, color: tokens.muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                _PlayButton(
                  playing: _playing,
                  enabled: _ready,
                  onTap: _togglePlay,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: 42,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            return GestureDetector(
                              key: const Key('case-voice-waveform'),
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (details) => _seekFraction(
                                constraints.maxWidth <= 0
                                    ? 0
                                    : details.localPosition.dx /
                                          constraints.maxWidth,
                              ),
                              onHorizontalDragUpdate: (details) =>
                                  _seekFraction(
                                    constraints.maxWidth <= 0
                                        ? 0
                                        : details.localPosition.dx /
                                              constraints.maxWidth,
                                  ),
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _WaveformPainter(
                                  samples: _samples,
                                  progress: progress,
                                  playedColor: isDark
                                      ? AppColors.primaryLight
                                      : AppColors.primaryDark,
                                  pendingColor: tokens.border,
                                  playheadColor: tokens.heading,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            _format(_position),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: tokens.muted,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            _format(_total),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: const Key('case-voice-speed'),
                    onTap: _toggleSpeed,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _speed == 1.5
                            ? (isDark ? AppColors.primary : AppColors.mint)
                            : tokens.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _speed == 1.5
                              ? AppColors.primaryDark
                              : tokens.border,
                          width: 1.4,
                        ),
                      ),
                      child: Text(
                        _speed == 1.5 ? '1.5x' : '1x',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  List<double> get _samples {
    if (widget.waveform.isNotEmpty) {
      return [
        for (final sample in widget.waveform) sample.clamp(0.0, 1.0),
      ];
    }
    // A deterministic stand-in keeps the scrubber readable for older reports
    // that never stored a waveform.
    return [
      for (var index = 0; index < 34; index++)
        (0.3 +
                math
                    .sin(index * 0.7)
                    .abs() *
                    0.42 +
                math
                    .sin(index * 0.23 + 1.1)
                    .abs() *
                    0.28)
            .clamp(0.14, 1.0),
    ];
  }

  static String _format(Duration duration) {
    final seconds = duration.inSeconds;
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return '$minutes:${rest.toString().padLeft(2, '0')}';
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.playing,
    required this.enabled,
    required this.onTap,
  });

  final bool playing;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tokens = NsColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('case-voice-play'),
        onTap: enabled ? onTap : null,
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: enabled
                ? (isDark ? AppColors.primary : AppColors.primaryDark)
                : tokens.border,
            shape: BoxShape.circle,
          ),
          child: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: 24,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.samples,
    required this.progress,
    required this.playedColor,
    required this.pendingColor,
    required this.playheadColor,
  });

  final List<double> samples;
  final double progress;
  final Color playedColor;
  final Color pendingColor;
  final Color playheadColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty || size.width <= 0 || size.height <= 0) return;
    const gap = 2.0;
    final barWidth = math.max(2.0, (size.width - gap * (samples.length - 1)) / samples.length);
    final paint = Paint()..style = PaintingStyle.fill;

    for (var index = 0; index < samples.length; index++) {
      final x = index * (barWidth + gap);
      final ratio = samples.length == 1 ? 1.0 : index / (samples.length - 1);
      final height = math.max(3.0, samples[index].clamp(0.0, 1.0) * size.height);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, (size.height - height) / 2, barWidth, height),
        Radius.circular(barWidth / 2),
      );
      paint.color = ratio <= progress ? playedColor : pendingColor;
      canvas.drawRRect(rect, paint);
    }

    final playheadX = progress.clamp(0.0, 1.0) * size.width;
    canvas.drawLine(
      Offset(playheadX, 0),
      Offset(playheadX, size.height),
      Paint()
        ..color = playheadColor
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WaveformPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.samples != samples ||
      oldDelegate.playedColor != playedColor ||
      oldDelegate.pendingColor != pendingColor;
}
