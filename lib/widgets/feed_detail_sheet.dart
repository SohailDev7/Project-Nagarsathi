import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/user_profile.dart';
import '../constants/app_theme.dart';
import 'ns_primary_button.dart';
import 'ns_user_avatar.dart';
import 'ns_ward_notice_card.dart';
import 'feed_shared.dart';

/// The report page: a sheet with the photo, the words, and the facts in
/// grouped rows.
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
    final place = report.locationLabel ?? report.coordinates;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    report.category.label(strings),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      color: tokens.heading,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _StatusPill(label: statusLabel, dotColor: statusColor),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                NsUserAvatar(
                  profile: author.avatarProfile,
                  size: 24,
                  color: author.avatarProfile.hasCustomAvatar
                      ? null
                      : author.avatarColor,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    [
                      author.displayName,
                      if (author.handle != null &&
                          author.handle != author.displayName)
                        author.handle!,
                      feedRelativeTime(report.createdAt, strings),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: tokens.muted,
                    ),
                  ),
                ),
              ],
            ),
            if (report.photoUrls.isNotEmpty) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: _DetailMediaCarousel(
                  photoUrls: report.photoUrls,
                  fallbackIcon: report.category.icon,
                  onTapPhoto: onOpenPhoto,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              report.description,
              style: TextStyle(
                fontSize: 15,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: tokens.ink,
              ),
            ),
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
            if (report.hasWardAcknowledgement ||
                report.isSlaExtended ||
                report.progressNotes.isNotEmpty) ...[
              const SizedBox(height: 16),
              if (report.hasWardAcknowledgement) ...[
                NsWardAcknowledgementBanner(report: report, compact: true),
                const SizedBox(height: 10),
              ],
              if (report.isSlaExtended &&
                  (report.slaExtensionReason ?? '').trim().isNotEmpty) ...[
                NsSlaExtensionNoticeCard(
                  reason: report.slaExtensionReason!.trim(),
                  extendedUntil: report.slaExtendedUntil,
                ),
                const SizedBox(height: 10),
              ],
              if (report.progressNotes.isNotEmpty)
                NsOfficialNoticeCard(
                  note: report.progressNotes.first,
                ),
            ],
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  if (place.isNotEmpty)
                    _DetailRow(
                      icon: Icons.place_rounded,
                      label: 'Place',
                      value: place,
                    ),
                  if (place.isNotEmpty)
                    Divider(height: 1, color: tokens.hairline),
                  _DetailRow(
                    icon: Icons.schedule_rounded,
                    label: 'Reported',
                    value: feedRelativeTime(report.createdAt, strings),
                  ),
                  if (onOpenTimeline != null) ...[
                    Divider(height: 1, color: tokens.hairline),
                    InkWell(
                      key: const Key('feed-detail-open-timeline'),
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(16),
                      ),
                      onTap: onOpenTimeline,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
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
                  ],
                ],
              ),
            ),
            if (isMine && report.canReopen && onReopen != null) ...[
              const SizedBox(height: 16),
              _PillButton(
                key: const Key('feed-detail-reopen-btn'),
                label: strings.reportReopen,
                icon: Icons.restart_alt_rounded,
                background: tokens.amberSurface,
                foreground: tokens.amberText,
                onPressed: busy ? null : onReopen,
              ),
            ],
            if (isMine && report.canEditOrWithdraw) ...[
              const SizedBox(height: 16),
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
      ),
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
      padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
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
          child: SizedBox(
            height: 46,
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
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline, width: 1),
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
/// natural aspect ratio (from 9:16 portrait through 16:9 landscape).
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

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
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
                            duration: const Duration(milliseconds: 160),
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
