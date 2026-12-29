import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/user_profile.dart';
import '../constants/app_theme.dart';
import 'ns_primary_button.dart';
import 'ns_upvote_button.dart';
import 'ns_user_avatar.dart';
import 'ns_ward_notice_card.dart';
import 'feed_shared.dart';

/// The report page as a standalone scrollable view.
///
/// [FeedReportSheet] reuses [FeedDetailContent] inside its expandable sheet;
/// this wrapper stays for direct use and tests.
class FeedDetailSheet extends StatelessWidget {
  const FeedDetailSheet({
    super.key,
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.busy,
    required this.onOpenPhoto,
    required this.onEdit,
    required this.onWithdraw,
    this.onReopen,
    this.onOpenTimeline,
    this.onViewResolution,
    this.upvoted = false,
    this.onUpvote,
    this.downvoted = false,
    this.onDownvote,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final bool busy;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;
  final VoidCallback? onReopen;
  final VoidCallback? onOpenTimeline;
  final VoidCallback? onViewResolution;
  final bool upvoted;
  final VoidCallback? onUpvote;
  final bool downvoted;
  final VoidCallback? onDownvote;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: FeedDetailContent(
          report: report,
          isMine: isMine,
          liveProfile: liveProfile,
          busy: busy,
          upvoted: upvoted,
          onUpvote: onUpvote,
          downvoted: downvoted,
          onDownvote: onDownvote,
          onOpenPhoto: onOpenPhoto,
          onEdit: onEdit,
          onWithdraw: onWithdraw,
          onReopen: onReopen,
          onOpenTimeline: onOpenTimeline,
          onViewResolution: onViewResolution,
          padding: EdgeInsets.zero,
        ),
      ),
    );
  }
}

/// The Reddit-shaped post body shared by the detail sheet and the expandable
/// report sheet. It carries the community line, author, title, media, separate
/// vote controls, official notices, grouped facts, and author actions.
class FeedDetailContent extends StatelessWidget {
  const FeedDetailContent({
    super.key,
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.busy,
    required this.onOpenPhoto,
    required this.onEdit,
    required this.onWithdraw,
    this.onReopen,
    this.onOpenTimeline,
    this.onViewResolution,
    this.upvoted = false,
    this.onUpvote,
    this.downvoted = false,
    this.onDownvote,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 20, 24),
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final bool busy;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;
  final VoidCallback? onReopen;
  final VoidCallback? onOpenTimeline;
  final VoidCallback? onViewResolution;
  final bool upvoted;
  final VoidCallback? onUpvote;
  final bool downvoted;
  final VoidCallback? onDownvote;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final author = resolveFeedAuthor(report, isMine, liveProfile, strings);
    final (statusLabel, statusColor) = feedStatusStyle(
      report.status,
      strings,
      tokens,
    );
    final place = report.locationLabel?.trim().isNotEmpty == true
        ? report.locationLabel!.trim()
        : (report.coordinates.trim().isNotEmpty
              ? report.coordinates
              : '');
    final hasNotes = report.progressNotes.isNotEmpty;
    final hasWard = report.hasWardAcknowledgement;
    final hasSla =
        report.isSlaExtended &&
        (report.slaExtensionReason ?? '').trim().isNotEmpty;
    final showVotes = onUpvote != null || onDownvote != null;

    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Community / category line plus the status capsule.
          Row(
            children: [
              Icon(report.category.icon, size: 16, color: tokens.accentText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  report.category.label(strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                    color: tokens.accentText,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _StatusPill(label: statusLabel, dotColor: statusColor),
            ],
          ),
          const SizedBox(height: 8),
          // Author row.
          Row(
            children: [
              NsUserAvatar(
                profile: author.avatarProfile,
                size: 28,
                color: author.avatarProfile.hasCustomAvatar
                    ? null
                    : author.avatarColor,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 1,
                  children: [
                    Text(
                      author.displayName,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                      ),
                    ),
                    if (author.handle != null &&
                        author.handle != author.displayName)
                      Text(
                        author.handle!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: tokens.muted,
                        ),
                      ),
                    Text(
                      '· ${feedRelativeTime(report.createdAt, strings)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (report.photoUrls.isNotEmpty) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: _DetailMediaCarousel(
                photoUrls: report.photoUrls,
                fallbackIcon: report.category.icon,
                onTapPhoto: onOpenPhoto,
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Description is the post title.
          Text(
            report.description,
            style: TextStyle(
              fontSize: 18,
              height: 1.35,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: tokens.heading,
            ),
          ),
          if (showVotes) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                if (onUpvote != null)
                  _VotePill(
                    activeColor: tokens.accentText,
                    activeSurface: tokens.mint,
                    active: upvoted,
                    child: NsUpvoteButton(
                      key: const Key('feed-detail-upvote'),
                      count: report.upvoteCount,
                      upvoted: upvoted,
                      onTap: onUpvote!,
                    ),
                  ),
                if (onUpvote != null && onDownvote != null)
                  const SizedBox(width: 8),
                if (onDownvote != null)
                  _VotePill(
                    activeColor: const Color(0xFFD64545),
                    activeSurface: tokens.errorBorder.withValues(alpha: 0.14),
                    active: downvoted,
                    child: NsDownvoteButton(
                      key: const Key('feed-detail-downvote'),
                      count: report.downvoteCount,
                      downvoted: downvoted,
                      onTap: onDownvote!,
                    ),
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      if (onUpvote != null)
                        Text(
                          strings.feedUpvotesCount(report.upvoteCount),
                          key: const Key('feed-detail-upvote-count'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                      if (onDownvote != null)
                        Text(
                          strings.feedDownvotesCount(report.downvoteCount),
                          key: const Key('feed-detail-downvote-count'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (hasWard || hasSla || hasNotes) ...[
            const SizedBox(height: 14),
            if (hasWard) ...[
              NsWardAcknowledgementBanner(report: report, compact: true),
              if (hasSla || hasNotes) const SizedBox(height: 10),
            ],
            if (hasSla) ...[
              NsSlaExtensionNoticeCard(
                reason: report.slaExtensionReason!.trim(),
                extendedUntil: report.slaExtendedUntil,
              ),
              if (hasNotes) const SizedBox(height: 10),
            ],
            if (hasNotes) ...[
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.campaign_rounded,
                      size: 15,
                      color: tokens.skyText,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      strings.officialNoticesTitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.skyText,
                      ),
                    ),
                  ],
                ),
              ),
              for (final note in report.progressNotes) ...[
                NsOfficialNoticeCard(
                  key: Key('feed-official-notice-${note.id}'),
                  note: note,
                  timeLabel: feedRelativeTime(note.createdAt, strings),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ],
          if (report.isDisputed &&
              ((report.reopenExplanation ?? '').trim().isNotEmpty ||
                  report.reopenPhotos.isNotEmpty)) ...[
            const SizedBox(height: 16),
            Container(
              key: const Key('feed-detail-reopen-info'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.errorBorder.withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.restart_alt_rounded,
                        size: 16,
                        color: tokens.amberText,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          strings.reportReopen,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.heading,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if ((report.reopenExplanation ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      report.reopenExplanation!.trim(),
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: tokens.ink,
                      ),
                    ),
                  ],
                  if (report.reopenPhotos.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 16 / 10,
                        child: Image.network(
                          report.reopenPhotos.first,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: tokens.mint,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.broken_image_rounded,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          // Grouped facts card: place, reported time, and the timeline row.
          Container(
            decoration: BoxDecoration(
              color: tokens.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                if (place.isNotEmpty) ...[
                  _DetailRow(
                    icon: Icons.place_rounded,
                    label: 'Place',
                    value: place,
                  ),
                  Divider(height: 1, color: tokens.hairline.withValues(alpha: 0.5)),
                ],
                _DetailRow(
                  icon: Icons.schedule_rounded,
                  label: 'Reported',
                  value: feedRelativeTime(report.createdAt, strings),
                ),
                if (onOpenTimeline != null) ...[
                  Divider(
                    height: 1,
                    color: tokens.hairline.withValues(alpha: 0.5),
                  ),
                  InkWell(
                    key: const Key('feed-detail-open-timeline'),
                    onTap: onOpenTimeline,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                        child: Row(
                          children: [
                            Icon(
                              Icons.timeline_rounded,
                              size: 16,
                              color: tokens.accentText,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                strings.viewFullTimeline,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.accentText,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: tokens.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (isMine && report.canReopen && onReopen != null) ...[
            const SizedBox(height: 12),
            _PillButton(
              key: const Key('feed-detail-reopen-btn'),
              label: strings.reportReopen,
              icon: Icons.restart_alt_rounded,
              background: tokens.amberSurface,
              foreground: tokens.amberText,
              onPressed: busy ? null : onReopen,
            ),
          ],
          if (report.isResolved && onViewResolution != null) ...[
            const SizedBox(height: 12),
            Material(
              color: tokens.mint,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('feed-detail-view-resolution'),
                onTap: onViewResolution,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.compare_rounded,
                        size: 18,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'View resolution · Before & After',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.accentText,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: tokens.accentText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (isMine && report.canEditOrWithdraw) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _PillButton(
                    label: strings.reportEdit,
                    icon: Icons.edit_outlined,
                    background: tokens.surfaceSoft,
                    foreground: tokens.heading,
                    onPressed: busy ? null : onEdit,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PillButton(
                    label: strings.reportWithdraw,
                    icon: Icons.delete_outline_rounded,
                    background: const Color(0xFFB3261E),
                    foreground: Colors.white,
                    onPressed: busy ? null : onWithdraw,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _VotePill extends StatelessWidget {
  const _VotePill({
    required this.active,
    required this.activeColor,
    required this.activeSurface,
    required this.child,
  });

  final bool active;
  final Color activeColor;
  final Color activeSurface;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: active ? activeSurface : tokens.surfaceSoft,
      shape: StadiumBorder(
        side: BorderSide(
          color: active
              ? activeColor.withValues(alpha: 0.32)
              : tokens.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 38),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 7, 14, 7),
        child: Row(
          children: [
            Icon(icon, size: 16, color: tokens.muted),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.heading,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.dotColor});

  final String label;
  final Color dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(9, 5, 11, 5),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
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
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.heading,
            ),
          ),
        ],
      ),
    );
  }
}

/// Flat capsule button used inside sheets.
class _PillButton extends StatelessWidget {
  const _PillButton({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;

    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: foreground,
                    ),
                  ),
                  if (icon != null) ...[
                    const SizedBox(width: 7),
                    Icon(icon, size: 17, color: foreground),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty and error card for the feed.
class FeedMessageCard extends StatelessWidget {
  const FeedMessageCard({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border, width: 1),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: tokens.surfaceSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 26, color: tokens.muted),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.3,
              color: tokens.heading,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 18),
            NsPrimaryButton(
              label: actionLabel!,
              height: 44,
              applePill: true,
              color: scheme.primary,
              foregroundColor: scheme.onPrimary,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// Adaptive photo carousel used inside the detail sheet. It keeps each photo's
/// natural aspect ratio (from 4:5 portrait through 16:9 landscape).
class _DetailMediaCarousel extends StatefulWidget {
  const _DetailMediaCarousel({
    required this.photoUrls,
    required this.fallbackIcon,
    required this.onTapPhoto,
  });

  final List<String> photoUrls;
  final IconData fallbackIcon;
  final ValueChanged<int> onTapPhoto;

  @override
  State<_DetailMediaCarousel> createState() => _DetailMediaCarouselState();
}

class _DetailMediaCarouselState extends State<_DetailMediaCarousel> {
  static final Map<String, double> _ratioCache = {};
  static const double _minRatio = 4 / 5;
  static const double _maxRatio = 16 / 9;

  int _photoIndex = 0;
  final List<(ImageStream, ImageStreamListener)> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _resolveRatios();
  }

  @override
  void didUpdateWidget(covariant _DetailMediaCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrls != widget.photoUrls) {
      _clearSubscriptions();
      _photoIndex = 0;
      _resolveRatios();
    }
  }

  @override
  void dispose() {
    _clearSubscriptions();
    super.dispose();
  }

  void _clearSubscriptions() {
    for (final (stream, listener) in _subscriptions) {
      // A failed load can dispose the stream before the widget unmounts.
      try {
        stream.removeListener(listener);
      } catch (_) {
        // Nothing to detach from a stream that is already gone.
      }
    }
    _subscriptions.clear();
  }

  void _resolveRatios() {
    for (final url in widget.photoUrls) {
      if (_ratioCache.containsKey(url) || url.trim().isEmpty) continue;
      final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        final width = info.image.width.toDouble();
        final height = info.image.height.toDouble();
        if (width > 0 && height > 0) {
          _ratioCache[url] = (width / height).clamp(_minRatio, _maxRatio);
          if (mounted) setState(() {});
        }
        stream.removeListener(listener);
      }, onError: (_, _) => stream.removeListener(listener));
      stream.addListener(listener);
      _subscriptions.add((stream, listener));
    }
  }

  double get _activeAspectRatio {
    if (widget.photoUrls.isEmpty) return 4 / 3;
    final currentUrl =
        widget.photoUrls[_photoIndex.clamp(0, widget.photoUrls.length - 1)];
    return _ratioCache[currentUrl] ?? 4 / 3;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return AnimatedSize(
      duration: disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: AspectRatio(
          aspectRatio: _activeAspectRatio,
          child: ColoredBox(
            color: tokens.surfaceSoft,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  itemCount: widget.photoUrls.length,
                  onPageChanged: (index) => setState(() => _photoIndex = index),
                  itemBuilder: (_, index) => GestureDetector(
                    onTap: () => widget.onTapPhoto(index),
                    child: Image.network(
                      widget.photoUrls[index],
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(
                          widget.fallbackIcon,
                          size: 40,
                          color: tokens.muted,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.photoUrls.length > 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < widget.photoUrls.length; i++)
                          AnimatedContainer(
                            duration: disableAnimations
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            width: i == _photoIndex ? 7.5 : 5.5,
                            height: i == _photoIndex ? 7.5 : 5.5,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == _photoIndex
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.48),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
