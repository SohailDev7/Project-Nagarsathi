import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Plays one report clip inline.
///
/// The clip starts paused on its first frame, so a feed card shows the video
/// picture straight away, and one tap plays it. If the platform cannot play the
/// URL the tile keeps its space and says so, instead of failing the card.
class NsVideoTile extends StatefulWidget {
  const NsVideoTile({super.key, required this.url});

  final String url;

  @override
  State<NsVideoTile> createState() => _NsVideoTileState();
}

class _NsVideoTileState extends State<NsVideoTile> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _playing = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.url),
      );
      _controller = controller;
      controller.addListener(_onPlayerChanged);
      await controller.initialize();
      if (!mounted) return;
      setState(() => _ready = true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  void _onPlayerChanged() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    if (controller.value.isPlaying != _playing) {
      setState(() => _playing = controller.value.isPlaying);
    }
  }

  Future<void> _togglePlay() async {
    final controller = _controller;
    if (controller == null || !_ready) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      return;
    }
    if (controller.value.position >= controller.value.duration) {
      await controller.seekTo(Duration.zero);
    }
    await controller.play();
  }

  @override
  void dispose() {
    final controller = _controller;
    controller?.removeListener(_onPlayerChanged);
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    if (_failed) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Icon(
            Icons.videocam_off_rounded,
            size: 34,
            color: Colors.white70,
          ),
        ),
      );
    }

    if (!_ready || controller == null) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white70,
            ),
          ),
        ),
      );
    }

    final size = controller.value.size;
    return GestureDetector(
      onTap: _togglePlay,
      behavior: HitTestBehavior.opaque,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Colors.black,
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: size.width == 0 ? 16 : size.width,
                height: size.height == 0 ? 9 : size.height,
                child: VideoPlayer(controller),
              ),
            ),
          ),
          if (!_playing)
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 32,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
