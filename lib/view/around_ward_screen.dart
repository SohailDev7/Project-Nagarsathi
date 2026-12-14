import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/comment_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_route.dart';
import 'report_timeline_screen.dart';

/// Every report filed in one ward, newest first.
///
/// The citizen reaches this screen from the "Your ward" tile on home. The ward
/// comes from the saved profile ward, or from the detected location when no
/// ward is saved; without either, the screen asks the citizen to set it.
class AroundWardScreen extends StatefulWidget {
  const AroundWardScreen({
    super.key,
    required this.ward,
    this.reportService,
    this.commentService,
  });

  /// Ward number, or null when the app does not know the ward yet.
  final int? ward;

  /// Overridable for tests so the screen never contacts Firestore.
  final ReportService? reportService;
  final CommentService? commentService;

  @override
  State<AroundWardScreen> createState() => _AroundWardScreenState();
}

class _AroundWardScreenState extends State<AroundWardScreen> {
  static const _maxReports = 100;

  /// Comment counts are read for the newest reports only, to keep the screen
  /// fast on a large ward.
  static const _maxCommentCounts = 20;

  List<SubmittedReport> _reports = const [];
  Map<String, int> _commentCounts = const {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ward = widget.ward;
    if (ward == null) {
      setState(() {
        _loading = false;
        _error = null;
        _reports = const [];
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final all = await (widget.reportService ?? ReportService.instance)
          .allReports(limit: _maxReports);
      final mine =
          all
              .where(
                (report) =>
                    report.ward == ward &&
                    report.status != SubmittedReport.statusCancelled,
              )
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

      final counts = <String, int>{};
      final comments = widget.commentService ?? CommentService.instance;
      for (final report in mine.take(_maxCommentCounts)) {
        try {
          final preview = await comments.preview(report.id);
          if (preview.count > 0) counts[report.id] = preview.count;
        } catch (_) {
          // A missing count must not hide the report.
        }
      }

      if (!mounted) return;
      setState(() {
        _reports = mine;
        _commentCounts = counts;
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

  void _openReport(SubmittedReport report) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => ReportTimelineScreen(
          reportId: report.id,
          initialTitle: report.description,
          initialWard: report.ward == null ? null : 'Ward ${report.ward}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final ward = widget.ward;

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _load,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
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
                              strings.aroundWardTitle,
                              key: const Key('around-ward-title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 19,
                                height: 1.05,
                                fontWeight: FontWeight.w900,
                                color: tokens.heading,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (ward != null) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: NsChip(
                            label: 'Ward $ward',
                            icon: Icons.location_on_rounded,
                            compact: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      if (ward == null)
                        _buildNoWard(context)
                      else if (_loading)
                        const Padding(
                          padding: EdgeInsets.only(top: 60),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null)
                        _buildError(context, strings.retry)
                      else if (_reports.isEmpty)
                        _buildEmpty(context)
                      else
                        for (final report in _reports) ...[
                          _ReportTile(
                            key: Key('around-ward-report-${report.id}'),
                            report: report,
                            commentCount: _commentCounts[report.id] ?? 0,
                            onTap: () => _openReport(report),
                          ),
                          const SizedBox(height: 10),
                        ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNoWard(BuildContext context) {
    final tokens = NsColors.of(context);
    return NsCard(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
      child: Column(
        children: [
          Icon(Icons.location_off_rounded, size: 34, color: tokens.muted),
          const SizedBox(height: 12),
          Text(
            context.l10n.aroundWardNoWard,
            key: const Key('around-ward-no-ward'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, String retryLabel) {
    final tokens = NsColors.of(context);
    return NsCard(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
      child: Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 34, color: tokens.muted),
          const SizedBox(height: 12),
          Text(
            _error!,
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
            key: const Key('around-ward-retry'),
            label: retryLabel,
            icon: Icons.refresh_rounded,
            onPressed: _load,
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    final tokens = NsColors.of(context);
    return NsCard(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
      child: Column(
        children: [
          Icon(Icons.inbox_rounded, size: 34, color: tokens.muted),
          const SizedBox(height: 12),
          Text(
            context.l10n.aroundWardEmpty,
            key: const Key('around-ward-empty'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// One report in the ward list: description, place, status and comment count.
class _ReportTile extends StatelessWidget {
  const _ReportTile({
    super.key,
    required this.report,
    required this.commentCount,
    required this.onTap,
  });

  final SubmittedReport report;
  final int commentCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final place = (report.locationLabel ?? '').trim();
    final (statusLabel, statusTone) = _statusStyle(context, report.status);

    return NsCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      report.description.trim().isEmpty
                          ? strings.timelineUntitled
                          : report.description.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.3,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  NsChip(label: statusLabel, tone: statusTone, compact: true),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.place_rounded, size: 14, color: tokens.muted),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      place.isEmpty ? _wardText(report) : place,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _relativeTime(report.createdAt),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                  if (commentCount > 0) ...[
                    const SizedBox(width: 10),
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 13,
                      color: tokens.muted,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '$commentCount',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _wardText(SubmittedReport report) {
    if (report.ward == null) return '';
    return 'Ward ${report.ward}';
  }

  static (String, NsChipTone) _statusStyle(
    BuildContext context,
    String status,
  ) {
    final strings = context.l10n;
    switch (status) {
      case SubmittedReport.statusResolved:
        return (strings.statusResolved, NsChipTone.green);
      case SubmittedReport.statusAccepted:
        return (strings.reportStatusAccepted, NsChipTone.green);
      case SubmittedReport.statusRejected:
        return (strings.reportStatusRejected, NsChipTone.sun);
      case SubmittedReport.statusAssigned:
      case SubmittedReport.statusUnderReview:
      case 'in_progress':
        return (strings.statusInProgress, NsChipTone.sun);
      default:
        return (strings.statusReported, NsChipTone.sky);
    }
  }

  static String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    if (diff.inDays < 7) return '${diff.inDays}d';
    return '${time.day}/${time.month}';
  }
}
