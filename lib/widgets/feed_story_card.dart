import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/user_profile.dart';
import '../constants/app_theme.dart';
import 'ns_user_avatar.dart';
import 'feed_shared.dart';

/// A Reddit-shaped post card built from iOS grouped surfaces.
///
/// The card sits on the grey grouped canvas with a hairline border, a vertical
/// vote rail on the left, a community/author line, the report description as
/// the title, rounded media, and a compact action bar with a comment button
/// and the report's status. One tap opens the post sheet; a double tap on a
/// photo likes it.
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
  /// over the photo. Motion is skipped when Reduce Motion is on.
  void _handleDoubleTap() {
    HapticFeedback.mediumImpact();
    if (!widget.liked) widget.onLike();
    if (MediaQuery.disableAnimationsOf(context)) return;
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
    final placeLabel = report.locationLabel?.trim() ?? '';
    final place = placeLabel.isNotEmpty
        ? placeLabel
        : (report.ward != null
              ? 'Ward ${report.ward}'
              : (report.coordinates.trim().isNotEmpty
                    ? report.coordinates
                    : ''));
    final metaParts = <String>[
      if (place.isNotEmpty) place,
      if (widget.distanceLabel != null) widget.distanceLabel!,
    ];
    final metaLine = metaParts.join(' · ');
    final hasPhotos = report.photoUrls.isNotEmpty;
    final commentLabel = widget.commentCount > 0
        ? '${strings.feedComments} ${widget.commentCount}'
        : strings.feedComment;

    return Padding(
      key: Key('feed-report-${report.id}'),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: widget.onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _VoteRail(
                      upvoted: widget.liked,
                      upvoteCount: widget.likeCount,
                      downvoted: widget.downvoted,
                      downvoteCount: widget.downvoteCount,
                      upvoteTooltip: widget.liked
                          ? strings.feedRemoveUpvote
                          : strings.feedUpvote,
                      downvoteTooltip: widget.downvoted
                          ? strings.feedRemoveDownvote
                          : strings.feedDownvote,
                      upvoteSemantics: strings.feedUpvotesCount(
                        widget.likeCount,
                      ),
                      downvoteSemantics: strings.feedDownvotesCount(
                        widget.downvoteCount,
                      ),
                      onUpvote: widget.onLike,
                      onDownvote: widget.onDownvote,
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Community / category line, like a subreddit name.
                            Row(
                              children: [
                                Icon(
                                  report.category.icon,
                                  size: 14,
                                  color: tokens.accentText,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    report.category.label(strings),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.05,
                                      color: tokens.accentText,
                                    ),
                                  ),
                                ),
                                if (report.isEmergency) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    key: const Key('feed-emergency-badge'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDC2626),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.warning_amber_rounded,
                                          size: 11,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          strings.reportEmergencyBadge,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 6),
                            // Author row with a 44pt overflow target for your
                            // own editable report.
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                NsUserAvatar(
                                  profile: author.avatarProfile,
                                  size: 20,
                                  color: author.avatarProfile.hasCustomAvatar
                                      ? null
                                      : author.avatarColor,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 5,
                                    runSpacing: 1,
                                    children: [
                                      Text(
                                        author.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.heading,
                                        ),
                                      ),
                                      if (author.handle != null &&
                                          author.handle != author.displayName)
                                        Text(
                                          author.handle!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: tokens.muted,
                                          ),
                                        ),
                                      Text(
                                        '· ${feedRelativeTime(report.createdAt, strings)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          color: tokens.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _CardMenuButton(
                                  tooltip: MaterialLocalizations.of(
                                    context,
                                  ).showMenuTooltip,
                                  onTap: widget.onMore,
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            // The report description is the post title.
                            Text(
                              report.description,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                height: 1.32,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: tokens.heading,
                              ),
                            ),
                            if (metaLine.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    Icons.place_outlined,
                                    size: 13,
                                    color: tokens.muted,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      metaLine,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: tokens.muted,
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
                  ],
                ),
              ),
            ),
            if (hasPhotos)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    aspectRatio: 16 / 10,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          key: Key('feed-media-${report.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onTap,
                          onDoubleTap: _handleDoubleTap,
                          child: _CardMedia(
                            photoUrls: report.photoUrls,
                            fallbackIcon: report.category.icon,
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
              ),
            Divider(
              height: 1,
              thickness: 1,
              color: tokens.hairline.withValues(alpha: 0.45),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 10, 2),
              child: Row(
                children: [
                  _CardActionButton(
                    icon: Icons.chat_bubble_outline_rounded,
                    label: commentLabel,
                    tooltip: strings.feedComments,
                    onTap: widget.onComment,
                  ),
                  const Spacer(),
                  _StatusTag(label: statusLabel, dotColor: statusColor),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Vertical Reddit-style vote rail: up arrow + count above down arrow + count.
/// Both targets are 44pt and keep separate counts.
class _VoteRail extends StatelessWidget {
  const _VoteRail({
    required this.upvoted,
    required this.upvoteCount,
    required this.downvoted,
    required this.downvoteCount,
    required this.upvoteTooltip,
    required this.downvoteTooltip,
    required this.upvoteSemantics,
    required this.downvoteSemantics,
    required this.onUpvote,
    required this.onDownvote,
  });

  final bool upvoted;
  final int upvoteCount;
  final bool downvoted;
  final int downvoteCount;
  final String upvoteTooltip;
  final String downvoteTooltip;
  final String upvoteSemantics;
  final String downvoteSemantics;
  final VoidCallback onUpvote;
  final VoidCallback? onDownvote;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return SizedBox(
      width: 48,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _VoteRailButton(
            key: const Key('feed-card-upvote'),
            icon: Icons.arrow_upward_rounded,
            count: upvoteCount,
            active: upvoted,
            activeColor: tokens.accentText,
            activeSurface: tokens.mint,
            tooltip: upvoteTooltip,
            semanticLabel: upvoteTooltip,
            semanticValue: upvoteSemantics,
            onTap: onUpvote,
          ),
          const SizedBox(height: 2),
          _VoteRailButton(
            key: const Key('feed-card-downvote'),
            icon: Icons.arrow_downward_rounded,
            count: downvoteCount,
            active: downvoted,
            activeColor: const Color(0xFFD64545),
            activeSurface: tokens.errorBorder.withValues(alpha: 0.14),
            tooltip: downvoteTooltip,
            semanticLabel: downvoteTooltip,
            semanticValue: downvoteSemantics,
            onTap: onDownvote ?? () {},
          ),
        ],
      ),
    );
  }
}

class _VoteRailButton extends StatelessWidget {
  const _VoteRailButton({
    super.key,
    required this.icon,
    required this.count,
    required this.active,
    required this.activeColor,
    required this.activeSurface,
    required this.tooltip,
    required this.semanticLabel,
    required this.semanticValue,
    required this.onTap,
  });

  final IconData icon;
  final int count;
  final bool active;
  final Color activeColor;
  final Color activeSurface;
  final String tooltip;
  final String semanticLabel;
  final String semanticValue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: active,
        label: semanticLabel,
        value: semanticValue,
        child: Material(
          color: active ? activeSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: SizedBox(
              width: 44,
              height: 44,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: active ? activeColor : tokens.muted,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '$count',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: active ? activeColor : tokens.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Quiet status capsule with a coloured dot and text, never colour alone.
class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.label, required this.dotColor});

  final String label;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 17, color: tokens.muted),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CardMenuButton extends StatelessWidget {
  const _CardMenuButton({required this.tooltip, required this.onTap});

  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(
            Icons.more_horiz_rounded,
            size: 20,
            color: tokens.muted,
          ),
        ),
      ),
    );
  }
}

/// Rounded photos one page at a time, with a page counter pill when there is
/// more than one.
class _CardMedia extends StatefulWidget {
  const _CardMedia({required this.photoUrls, required this.fallbackIcon});

  final List<String> photoUrls;
  final IconData fallbackIcon;

  @override
  State<_CardMedia> createState() => _CardMediaState();
}

class _CardMediaState extends State<_CardMedia> {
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
          itemBuilder: (_, index) => Image.network(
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
          ),
        ),
        if (total > 1)
          Positioned(
            top: 10,
            right: 10,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.56),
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
      ],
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
              size: 84,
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
