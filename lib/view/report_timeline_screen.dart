import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/report_timeline.dart';
import '../repo/auth_service.dart';
import '../repo/report_timeline_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_status_timeline.dart';
import '../widgets/ns_ward_accountability_card.dart';
import '../widgets/ns_ward_notice_card.dart';

/// Full-screen status timeline of one citizen report (Apple HIG redesign).
///
/// Key improvements:
/// - Share button moved to the trailing toolbar with a 44×44 pt hit region.
/// - Compact headline + inline ward/tracking-code pill row.
/// - Upgraded `NsWardAccountabilityCard` with live SLA progress bar & Call pill.
/// - Dedicated **Official Ward Notices** section separated cleanly from the
///   milestone stepper card.
class ReportTimelineScreen extends StatefulWidget {
  const ReportTimelineScreen({
    super.key,
    required this.reportId,
    this.service = const ReportTimelineService(),
    this.initialTitle,
    this.initialWard,
    this.initialTrackingCode,
    this.focusCommentId,
  });

  final String reportId;
  final ReportTimelineService service;
  final String? initialTitle;
  final String? initialWard;
  final String? initialTrackingCode;

  /// Legacy notification deep-link flag; highlights official ward notices
  /// when present.
  final String? focusCommentId;

  @override
  State<ReportTimelineScreen> createState() => _ReportTimelineScreenState();
}

class _ReportTimelineScreenState extends State<ReportTimelineScreen> {
  ReportTimeline? _timeline;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final timeline = await widget.service.loadTimeline(widget.reportId);
      if (!mounted) return;
      setState(() {
        _timeline = timeline;
        _loading = false;
      });
    } on ReportTimelineServiceFailure catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = context.l10n.timelineLoadFailed;
        _loading = false;
      });
    }
  }

  Future<void> _shareTimeline() async {
    final timeline = _timeline;
    if (timeline == null) return;

    HapticFeedback.selectionClick();
    final rawTitle = timeline.title.trim();
    final title = rawTitle.isEmpty
        ? context.l10n.timelineUntitled
        : (rawTitle.length > 120
              ? '${rawTitle.substring(0, 117)}...'
              : rawTitle);
    final link = AuthService.reportTimelineLink(timeline.reportId);
    final message = '${context.l10n.timelineShareTitle(title)}\n$link';

    try {
      await SharePlus.instance.share(
        ShareParams(text: message, subject: context.l10n.shareTimeline),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: message));
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.timelineLinkCopied)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final timeline = _timeline;
    final rawTitle = (timeline?.title ?? widget.initialTitle ?? '').trim();
    final title = rawTitle.isEmpty ? strings.timelineUntitled : rawTitle;
    final ward = ((timeline?.ward ?? widget.initialWard) ?? '').trim();
    final trackingCode = (widget.initialTrackingCode ?? '').trim();
    final highlightNotices = (widget.focusCommentId ?? '').trim().isNotEmpty;

    return Scaffold(
      backgroundColor: tokens.background,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              decoration: BoxDecoration(
                color: tokens.background,
                border: Border(
                  bottom: BorderSide(
                    color: tokens.hairline.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Row(
                children: [
                  const NsBackButton(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      strings.timelineTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                        letterSpacing: -0.35,
                      ),
                    ),
                  ),
                  if (timeline != null)
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        key: const Key('share-timeline'),
                        tooltip: strings.shareTimeline,
                        onPressed: _shareTimeline,
                        icon: Icon(
                          Icons.ios_share_rounded,
                          size: 20,
                          color: tokens.accentText,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          title,
                          key: const Key('timeline-title'),
                          style: TextStyle(
                            fontSize: 24,
                            height: 1.18,
                            fontWeight: FontWeight.w700,
                            color: tokens.heading,
                            letterSpacing: -0.6,
                          ),
                        ),
                        if (ward.isNotEmpty || trackingCode.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (ward.isNotEmpty)
                                NsChip(
                                  label: ward,
                                  icon: Icons.location_on_rounded,
                                  compact: true,
                                ),
                              if (trackingCode.isNotEmpty)
                                NsChip(
                                  key: const Key('timeline-tracking-code'),
                                  label: trackingCode,
                                  icon: Icons.confirmation_number_outlined,
                                  compact: true,
                                ),
                            ],
                          ),
                        ],
                        if (highlightNotices) ...[
                          const SizedBox(height: 14),
                          Container(
                            key: const Key('timeline-comment-context'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.skySurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: tokens.skyText.withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.campaign_rounded,
                                  size: 17,
                                  color: tokens.skyText,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    strings.officialNoticesTitle,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.skyText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        if (timeline != null) ...[
                          NsWardAccountabilityCard(timeline: timeline),
                          const SizedBox(height: 16),
                        ],
                        if (timeline != null && timeline.hasProgressNotes) ...[
                          Padding(
                            padding: const EdgeInsets.only(left: 2, bottom: 8),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.campaign_rounded,
                                  size: 17,
                                  color: tokens.skyText,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  strings.officialNoticesTitle,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.heading,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final note in timeline.progressNotes)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: NsOfficialNoticeCard(
                                key: Key('timeline-note-${note.id}'),
                                note: note,
                                highlighted: highlightNotices,
                              ),
                            ),
                          const SizedBox(height: 8),
                        ],
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: tokens.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: tokens.hairline.withValues(alpha: 0.6),
                            ),
                          ),
                          child: _buildBody(context, timeline),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ReportTimeline? timeline) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    if (_loading) {
      return const SizedBox(
        height: 160,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.cloud_off_rounded, size: 34, color: tokens.muted),
          const SizedBox(height: 12),
          Text(
            _error!,
            key: const Key('timeline-error'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 16),
          NsOutlineButton(
            key: const Key('timeline-retry'),
            label: strings.retry,
            icon: Icons.refresh_rounded,
            onPressed: _load,
          ),
        ],
      );
    }

    if (timeline == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.timeline_rounded, size: 34, color: tokens.muted),
          const SizedBox(height: 12),
          Text(
            strings.timelineEmptyTitle,
            key: const Key('timeline-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.timelineEmptyBody,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: tokens.muted,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsStatusTimeline(timeline: timeline),
        if (timeline.hasProgressNotes) ...[
          const SizedBox(height: 24),
          Divider(color: tokens.hairline, height: 1),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(
                Icons.campaign_rounded,
                size: 17,
                color: tokens.accentText,
              ),
              const SizedBox(width: 7),
              Text(
                'Updates from the ward',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final note in timeline.progressNotes)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                key: Key('timeline-note-${note.id}'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: tokens.hairline, width: 1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.hasAuthor ? note.author : 'Ward office',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note.body,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: tokens.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
