import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/app_strings.dart';
import '../model/report_timeline.dart';
import '../repo/auth_service.dart';
import '../repo/report_timeline_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_status_timeline.dart';
import '../widgets/ns_ward_accountability_card.dart';

/// Full-screen status timeline of one citizen report.
///
/// The screen loads the report and its milestones through [ReportTimelineService].
/// While it loads, and when the report has no recorded timeline, the title and
/// ward from the feed are shown so the screen never looks empty by mistake.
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

  /// Firestore document id of the report.
  final String reportId;

  /// Overridable for tests so the screen never contacts Firestore.
  final ReportTimelineService service;

  /// Title already known by the feed, shown before the record loads.
  final String? initialTitle;

  /// Ward already known by the feed, shown before the record loads.
  final String? initialWard;

  /// Tracking code carried by a notification, shown as a chip when known.
  final String? initialTrackingCode;

  /// Set when the screen was opened from an official-comment notification.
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

  /// Opens the native share sheet with the public timeline link.
  ///
  /// Anyone who has this link can read the approved public timeline, so it is
  /// only offered once the report loaded.
  Future<void> _shareTimeline() async {
    final timeline = _timeline;
    if (timeline == null) return;

    HapticFeedback.selectionClick();
    final rawTitle = timeline.title.trim();
    // A long description is cut so the shared text stays short.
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
      // No share sheet (or a test harness): copying still works.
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

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NsTokens.maxContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const NsBackButton(),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            strings.timelineTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              height: 1.05,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    Text(
                      title,
                      key: const Key('timeline-title'),
                      style: TextStyle(
                        fontSize: 25,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                        letterSpacing: -0.8,
                      ),
                    ),
                    if (ward.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: NsChip(
                          label: ward,
                          icon: Icons.location_on_rounded,
                          compact: true,
                        ),
                      ),
                    ],
                    if (trackingCode.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: NsChip(
                          key: const Key('timeline-tracking-code'),
                          label: trackingCode,
                          icon: Icons.confirmation_number_outlined,
                          compact: true,
                        ),
                      ),
                    ],
                    if ((widget.focusCommentId ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      NsCard(
                        key: const Key('timeline-comment-context'),
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: [
                            Icon(
                              Icons.forum_rounded,
                              size: 18,
                              color: tokens.accentText,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                strings.timelineCommentContext,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.3,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.heading,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (timeline != null) ...[
                      NsWardAccountabilityCard(timeline: timeline),
                      const SizedBox(height: 16),
                    ],
                    NsCard(
                      padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
                      child: _buildBody(context, timeline),
                    ),
                    if (timeline != null) ...[
                      const SizedBox(height: 20),
                      NsOutlineButton(
                        key: const Key('share-timeline'),
                        label: strings.shareTimeline,
                        icon: Icons.share_rounded,
                        tone: NsOutlineTone.green,
                        onPressed: _shareTimeline,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ReportTimeline? timeline) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    if (_loading) {
      return const SizedBox(
        height: 180,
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
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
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
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            strings.timelineEmptyBody,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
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
