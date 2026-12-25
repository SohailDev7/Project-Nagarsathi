import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/user_profile.dart';
import '../constants/app_theme.dart';
import 'ns_user_avatar.dart';
import 'feed_shared.dart';

/// A full-bleed story card: the photo fills the card and the report is written
/// over its lower half. One tap opens the report, a double tap likes it.
class FeedStoryCard extends StatefulWidget {
  const FeedStoryCard({
    super.key,
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.onTap,
    required this.onMore,
    required this.liked,
    required this.likeCount,
    required this.commentCount,
    required this.onLike,
    required this.onComment,
    this.downvoted = false,
    this.downvoteCount = 0,
    this.onDownvote,
    this.distanceLabel,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final VoidCallback onTap;
  final VoidCallback onMore;
  final bool liked;
  final int likeCount;
  final int commentCount;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final bool downvoted;
  final int downvoteCount;
  final VoidCallback? onDownvote;
  final String? distanceLabel;

  @override
  State<FeedStoryCard> createState() => _FeedStoryCardState();
}

class _FeedStoryCardState extends State<FeedStoryCard> {
  bool _bursting = false;
  int _burstKey = 0;

  /// A double tap likes the report (never unlikes it) and answers with a heart
  /// over the photo.
  void _handleDoubleTap() {
    HapticFeedback.mediumImpact();
    if (!widget.liked) widget.onLike();
    setState(() {
      _bursting = true;
      _burstKey++;
    });
  }

  void _handleBurstEnd() {
    if (mounted && _bursting) setState(() => _bursting = false);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final report = widget.report;
    final author = resolveFeedAuthor(
      report,
      widget.isMine,
      widget.liveProfile,
      strings,
    );
    final (statusLabel, statusColor) = feedStatusStyle(
      report.status,
      strings,
      tokens,
    );
    final place = report.locationLabel ?? report.coordinates;
    final showMenu = widget.isMine && report.canEditOrWithdraw;

    return Padding(
      key: Key('feed-report-${report.id}'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: AspectRatio(
        aspectRatio: 4 / 5,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The photo is the card. One tap opens the report.
              GestureDetector(
                key: Key('feed-media-${report.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                // A double tap only means "like" over a photo. Without one the
                // card keeps an instant single tap, so the report page opens
                // without the double-tap delay.
                onDoubleTap: report.photoUrls.isEmpty ? null : _handleDoubleTap,
                child: report.photoUrls.isEmpty
                    ? _CategoryBackdrop(report: report)
                    : _StoryMedia(
                        photoUrls: report.photoUrls,
                        fallbackIcon: report.category.icon,
                      ),
              ),

              // Dark scrim so the words stay readable over any photo.
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.34),
                          Colors.black.withValues(alpha: 0.04),
                          Colors.black.withValues(alpha: 0.72),
                          Colors.black.withValues(alpha: 0.9),
                        ],
                        stops: const [0, 0.28, 0.62, 1],
                      ),
                    ),
                  ),
                ),
              ),

              // Status, top left.
              Positioned(
                top: 12,
                left: 12,
                child: IgnorePointer(
                  child: _GlassPill(dotColor: statusColor, label: statusLabel),
                ),
              ),

              // Like and comment, top right.
              Positioned(
                top: 10,
                right: 10,
                child: _GlassActions(
                  liked: widget.liked,
                  likeCount: widget.likeCount,
                  downvoted: widget.downvoted,
                  downvoteCount: widget.downvoteCount,
                  commentCount: widget.commentCount,
                  likeTooltip: widget.liked
                      ? strings.feedRemoveUpvote
                      : strings.feedUpvote,
                  downvoteTooltip: widget.downvoted
                      ? strings.feedRemoveDownvote
                      : strings.feedDownvote,
                  commentTooltip: strings.feedComments,
                  onLike: widget.onLike,
                  onDownvote: widget.onDownvote,
                  onComment: widget.onComment,
                ),
              ),

              // The report, written over the photo.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(18, 0, showMenu ? 62 : 18, 18),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          report.category.label(strings).toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: Colors.white.withValues(alpha: 0.82),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          report.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.3,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            NsUserAvatar(
                              profile: author.avatarProfile,
                              size: 22,
                              color: author.avatarProfile.hasCustomAvatar
                                  ? null
                                  : author.avatarColor,
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                author.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (author.handle != null &&
                                author.handle != author.displayName) ...[
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  author.handle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                            ],
                            Text(
                              '  ·  ',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.55),
                              ),
                            ),
                            Text(
                              feedRelativeTime(report.createdAt, strings),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                        if (place.isNotEmpty ||
                            widget.distanceLabel != null) ...[
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Icon(
                                Icons.place_rounded,
                                size: 12,
                                color: Colors.white.withValues(alpha: 0.7),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  [
                                    if (place.isNotEmpty) place,
                                    if (widget.distanceLabel != null)
                                      widget.distanceLabel!,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white.withValues(alpha: 0.7),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

              // The author's own report keeps its menu.
              if (showMenu)
                Positioned(
                  right: 12,
                  bottom: 14,
                  child: _GlassCircleButton(
                    icon: Icons.more_horiz_rounded,
                    tooltip: strings.feedFilters,
                    onTap: widget.onMore,
                  ),
                ),

              if (_bursting)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: _HeartBurst(
                        key: ValueKey(_burstKey),
                        onEnd: _handleBurstEnd,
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

/// Photos that fill the card, one page each, with a page counter on top.
class _StoryMedia extends StatefulWidget {
  const _StoryMedia({required this.photoUrls, required this.fallbackIcon});

  final List<String> photoUrls;

  final IconData fallbackIcon;

  @override
  State<_StoryMedia> createState() => _StoryMediaState();
}

class _StoryMediaState extends State<_StoryMedia> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    final total = widget.photoUrls.length;

    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          itemCount: total,
          onPageChanged: (index) => setState(() => _index = index),
          itemBuilder: (_, index) {
            return Image.network(
              widget.photoUrls[index],
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => ColoredBox(
                color: tokens.surfaceSoft,
                child: Center(
                  child: Icon(
                    widget.fallbackIcon,
                    size: 40,
                    color: tokens.muted,
                  ),
                ),
              ),
            );
          },
        ),
        if (total > 1)
          Positioned(
            top: 14,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_index + 1}/$total',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A dark tile for a report that has no photo: the category icon, large and
/// faint, behind the words.
class _CategoryBackdrop extends StatelessWidget {
  const _CategoryBackdrop({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDark ? tokens.surfaceSoft : tokens.heading,
      ),
      child: Center(
        child: Icon(
          report.category.icon,
          size: 104,
          color: Colors.white.withValues(alpha: 0.12),
        ),
      ),
    );
  }
}

/// Small dark capsule with a coloured dot and a white label.
class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.dotColor, required this.label});

  final Color dotColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// Upvote, downvote and comment, floating over the photo.
class _GlassActions extends StatelessWidget {
  const _GlassActions({
    required this.liked,
    required this.likeCount,
    required this.downvoted,
    required this.downvoteCount,
    required this.commentCount,
    required this.likeTooltip,
    required this.downvoteTooltip,
    required this.commentTooltip,
    required this.onLike,
    required this.onDownvote,
    required this.onComment,
  });

  final bool liked;
  final int likeCount;
  final bool downvoted;
  final int downvoteCount;
  final int commentCount;
  final String likeTooltip;
  final String downvoteTooltip;
  final String commentTooltip;
  final VoidCallback onLike;
  final VoidCallback? onDownvote;
  final VoidCallback onComment;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _GlassAction(
            key: const Key('feed-card-upvote'),
            icon: Icons.arrow_upward_rounded,
            color: liked ? const Color(0xFF7EE08B) : Colors.white,
            count: likeCount,
            tooltip: likeTooltip,
            showZeroCount: true,
            onTap: onLike,
          ),
          _GlassAction(
            key: const Key('feed-card-downvote'),
            icon: Icons.arrow_downward_rounded,
            color: downvoted ? const Color(0xFFFF8A80) : Colors.white,
            count: downvoteCount,
            tooltip: downvoteTooltip,
            showZeroCount: true,
            onTap: onDownvote ?? () {},
          ),
          _GlassAction(
            icon: Icons.chat_bubble_outline_rounded,
            color: Colors.white,
            count: commentCount,
            tooltip: commentTooltip,
            onTap: onComment,
          ),
        ],
      ),
    );
  }
}

class _GlassAction extends StatelessWidget {
  const _GlassAction({
    super.key,
    required this.icon,
    required this.color,
    required this.count,
    required this.tooltip,
    required this.onTap,
    this.showZeroCount = false,
  });

  final IconData icon;
  final Color color;
  final int count;
  final String tooltip;
  final VoidCallback onTap;
  final bool showZeroCount;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: color),
                if (count > 0 || showZeroCount) ...[
                  const SizedBox(width: 5),
                  Text(
                    '$count',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassCircleButton extends StatelessWidget {
  const _GlassCircleButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black.withValues(alpha: 0.42),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, size: 19, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

/// A white heart that pops over the media on a double tap, then fades away.
class _HeartBurst extends StatefulWidget {
  const _HeartBurst({super.key, required this.onEnd});

  final VoidCallback onEnd;

  @override
  State<_HeartBurst> createState() => _HeartBurstState();
}

class _HeartBurstState extends State<_HeartBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onEnd();
    });
    _controller.forward();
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
        final t = _controller.value;
        final scale =
            0.5 + 0.7 * Curves.elasticOut.transform((t / 0.55).clamp(0.0, 1.0));
        final opacity = t < 0.68 ? 1.0 : ((1 - t) / 0.32).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: const Icon(
              Icons.favorite_rounded,
              size: 96,
              color: Colors.white,
              shadows: [
                Shadow(
                  color: Color(0x66000000),
                  blurRadius: 24,
                  offset: Offset(0, 6),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
