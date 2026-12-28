import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/comment_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_upvote_button.dart';
import 'report_timeline_screen.dart';

/// Which slice of the ward reports the screen shows.
enum _WardFilter { all, active, resolved }

/// Every report filed in one ward, newest first.
///
/// The citizen reaches this screen from the "Your ward" tile on home. The ward
/// comes from the saved profile ward, or from the detected location when no
/// ward is saved; without either, the screen asks the citizen to set it.
///
/// The layout follows My Reports: a summary strip with counts and a bar of the
/// resolved share, a filter, then one card per report.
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
  _WardFilter _filter = _WardFilter.all;
  StreamSubscription<List<SubmittedReport>>? _liveSubscription;

  ReportService get _service =>
      widget.reportService ?? ReportService.instance;

  @override
  void initState() {
    super.initState();
    _load();
    _subscribeLive();
  }

  @override
  void dispose() {
    _liveSubscription?.cancel();
    super.dispose();
  }

  /// Live report snapshots keep ward cards and upvote counts current (US-34).
  void _subscribeLive() {
    _liveSubscription?.cancel();
    _liveSubscription = _service
        .watchReports(limit: _maxReports)
        ?.listen(_mergeLive, onError: (_) {});
  }

  void _mergeLive(List<SubmittedReport> incoming) {
    if (!mounted) return;
    final byId = {for (final report in incoming) report.id: report};
    final existingIds = _reports.map((report) => report.id).toSet();
    final merged = <SubmittedReport>[
      for (final report in _reports)
        if (!(byId[report.id] ?? report).isCancelled &&
            !(byId[report.id] ?? report).isHiddenFromPublic)
          byId[report.id] ?? report,
      for (final report in incoming)
        if (report.ward == widget.ward &&
            !report.isCancelled &&
            !report.isHiddenFromPublic &&
            !existingIds.contains(report.id))
          report,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    setState(() => _reports = merged);
  }

  void _replaceReport(SubmittedReport updated) {
    final index = _reports.indexWhere((report) => report.id == updated.id);
    if (index < 0 || !mounted) return;
    setState(() {
      _reports = [..._reports]..[index] = updated;
    });
  }

  Future<void> _toggleVote(SubmittedReport report, ReportVote vote) async {
    final uid = _service.currentUserId;
    if (uid == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.feedVoteFailed)),
        );
      }
      return;
    }
    final target = report.voteOf(uid) == vote ? null : vote;
    _replaceReport(report.withVote(uid, target));
    try {
      await _service.setVote(report.id, vote: target);
    } catch (_) {
      _replaceReport(report);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.feedVoteFailed)),
        );
      }
    }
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
      final all = await _service.allReports(limit: _maxReports);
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

  void _setFilter(_WardFilter filter) {
    if (_filter == filter) return;
    HapticFeedback.selectionClick();
    setState(() => _filter = filter);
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

  /// Submitted or In Progress. Resolved reports are not active.
  static bool _isActive(SubmittedReport report) =>
      report.status != SubmittedReport.statusResolved &&
      report.status != SubmittedReport.statusCancelled;

  static int _activeCount(List<SubmittedReport> reports) =>
      reports.where(_isActive).length;

  static int _resolvedCount(List<SubmittedReport> reports) => reports
      .where((report) => report.status == SubmittedReport.statusResolved)
      .length;

  bool _matches(SubmittedReport report) => switch (_filter) {
    _WardFilter.all => true,
    _WardFilter.active => _isActive(report),
    _WardFilter.resolved => report.status == SubmittedReport.statusResolved,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final ward = widget.ward;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final visible = _reports.where(_matches).toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          strings.aroundWardTitle,
          key: const Key('around-ward-title'),
        ),
      ),
      body: NsBackground(
        child: SafeArea(
          top: false,
          child: RefreshIndicator(
            color: tokens.accentText,
            onRefresh: _load,
            child: ListView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
              children: [
                if (ward != null) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: NsChip(
                      label: 'Ward $ward',
                      icon: Icons.location_on_rounded,
                      compact: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _SummaryStrip(
                  total: _reports.length,
                  active: _activeCount(_reports),
                  resolved: _resolvedCount(_reports),
                  subtitle: strings.aroundWardSubtitle,
                ),
                const SizedBox(height: 16),
                _FilterBar(
                  selected: _filter,
                  onSelect: _setFilter,
                  animate: !reduceMotion,
                ),
                const SizedBox(height: 14),
                if (ward == null)
                  _buildNoWard(context)
                else if (_loading)
                  const _LoadingList()
                else if (_error != null)
                  _buildError(context, strings.retry)
                else if (visible.isEmpty)
                  _EmptyState(
                    key: ValueKey('around-empty-${_filter.name}'),
                    filter: _filter,
                  )
                else
                  AnimatedSwitcher(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: Column(
                      key: ValueKey('around-list-${_filter.name}'),
                      children: [
                        for (final report in visible) ...[
                          _ReportCard(
                            key: Key('around-ward-report-${report.id}'),
                            report: report,
                            commentCount: _commentCounts[report.id] ?? 0,
                            upvoted: report.isUpvotedBy(_service.currentUserId),
                            downvoted: report.isDownvotedBy(
                              _service.currentUserId,
                            ),
                            onUpvote: () =>
                                _toggleVote(report, ReportVote.upvote),
                            onDownvote: () =>
                                _toggleVote(report, ReportVote.downvote),
                            onTap: () => _openReport(report),
                          ),
                          const SizedBox(height: 10),
                        ],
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

  Widget _buildNoWard(BuildContext context) {
    final tokens = NsColors.of(context);
    return _MessageCard(
      icon: Icons.location_off_rounded,
      message: context.l10n.aroundWardNoWard,
      messageKey: const Key('around-ward-no-ward'),
      tokens: tokens,
    );
  }

  Widget _buildError(BuildContext context, String retryLabel) {
    final tokens = NsColors.of(context);
    return _MessageCard(
      icon: Icons.cloud_off_rounded,
      message: _error!,
      tokens: tokens,
      action: NsOutlineButton(
        key: const Key('around-ward-retry'),
        label: retryLabel,
        icon: Icons.refresh_rounded,
        onPressed: _load,
      ),
    );
  }
}

/// Mint strip with three counts and a thin bar of the resolved share.
///
/// The bar compares resolved reports with active ones only, so withdrawn or
/// closed reports do not make the ward look worse.
class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.total,
    required this.active,
    required this.resolved,
    required this.subtitle,
  });

  final int total;
  final int active;
  final int resolved;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final open = active + resolved;
    final share = open == 0 ? 0.0 : resolved / open;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: tokens.mint,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _Stat(value: total, label: strings.myReportsFilterAll),
              _StatDivider(color: tokens.heading.withValues(alpha: 0.18)),
              _Stat(value: active, label: strings.myReportsFilterActive),
              _StatDivider(color: tokens.heading.withValues(alpha: 0.18)),
              _Stat(value: resolved, label: strings.reportStatusResolved),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: SizedBox(
              height: 6,
              width: double.infinity,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (share > 0)
                    Expanded(
                      flex: (share * 1000).round(),
                      child: ColoredBox(color: tokens.accentText),
                    ),
                  if (share < 1)
                    Expanded(
                      flex: 1000 - (share * 1000).round(),
                      child: ColoredBox(
                        color: tokens.heading.withValues(alpha: 0.14),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: tokens.heading.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            maxLines: 1,
            style: TextStyle(
              fontSize: 26,
              height: 1.05,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.1,
                color: tokens.heading.withValues(alpha: 0.65),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  const _StatDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: color,
    );
  }
}

/// Three equal segments in one track, with a sliding pill on the selection.
class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.selected,
    required this.onSelect,
    required this.animate,
  });

  final _WardFilter selected;
  final ValueChanged<_WardFilter> onSelect;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final options = <(_WardFilter, String)>[
      (_WardFilter.all, strings.myReportsFilterAll),
      (_WardFilter.active, strings.myReportsFilterActive),
      (_WardFilter.resolved, strings.myReportsFilterResolved),
    ];
    final index = options.indexWhere((option) => option.$1 == selected);

    return Container(
      height: 42,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segment = constraints.maxWidth / options.length;

          return Stack(
            children: [
              AnimatedPositioned(
                duration: animate
                    ? const Duration(milliseconds: 220)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                left: segment * index,
                top: 0,
                bottom: 0,
                width: segment,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: tokens.heading,
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final option in options)
                    Expanded(
                      child: _Segment(
                        key: Key('around-ward-filter-${option.$1.name}'),
                        label: option.$2,
                        selected: option.$1 == selected,
                        onTap: () => onSelect(option.$1),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 180),
                  style: TextStyle(
                    fontFamily: 'Geist',
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: -0.1,
                    color: selected ? tokens.surface : tokens.muted,
                  ),
                  child: Text(label, maxLines: 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One ward report: photo thumbnail, title, category, ward, status chip,
/// comments and when it was filed.
class _ReportCard extends StatelessWidget {
  const _ReportCard({
    super.key,
    required this.report,
    required this.commentCount,
    required this.upvoted,
    required this.downvoted,
    required this.onUpvote,
    required this.onDownvote,
    required this.onTap,
  });

  final SubmittedReport report;
  final int commentCount;
  final bool upvoted;
  final bool downvoted;
  final VoidCallback onUpvote;
  final VoidCallback onDownvote;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final photo = report.thumbnailUrl ?? report.photoUrl;
    final description = report.description.trim();
    final title = description.isEmpty
        ? report.category.label(strings)
        : description;
    final place = (report.locationLabel ?? '').trim();
    final meta = [
      report.category.label(strings),
      if (place.isEmpty)
        ?(report.ward == null ? null : 'Ward ${report.ward}')
      else
        place,
    ].join(' · ');
    final (statusLabel, statusTone) = _statusStyle(report.status, strings);

    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: tokens.hairline, width: 1),
            boxShadow: [
              BoxShadow(
                color: tokens.shadow.withValues(alpha: 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Thumbnail(
                photo: photo,
                icon: report.category.icon,
                tokens: tokens,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.25,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        NsChip(
                          label: statusLabel,
                          tone: statusTone,
                          compact: true,
                        ),
                        const SizedBox(width: 4),
                        NsUpvoteButton(
                          key: Key('around-ward-upvote-${report.id}'),
                          count: report.upvoteCount,
                          upvoted: upvoted,
                          onTap: onUpvote,
                          compact: true,
                        ),
                        const SizedBox(width: 2),
                        NsDownvoteButton(
                          key: Key('around-ward-downvote-${report.id}'),
                          count: report.downvoteCount,
                          downvoted: downvoted,
                          onTap: onDownvote,
                          compact: true,
                        ),
                        if (commentCount > 0) ...[
                          const SizedBox(width: 8),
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
                        const Spacer(),
                        Text(
                          _relativeTime(report.createdAt),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: tokens.muted,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.photo,
    required this.icon,
    required this.tokens,
  });

  final String? photo;
  final IconData icon;
  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox.expand(
              child: photo == null || photo!.isEmpty
                  ? _PhotoFallback(icon: icon, tokens: tokens)
                  : Image.network(
                      photo!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          _PhotoFallback(icon: icon, tokens: tokens),
                    ),
            ),
          ),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: tokens.surface,
                shape: BoxShape.circle,
                border: Border.all(color: tokens.hairline, width: 1),
              ),
              child: Icon(icon, size: 13, color: tokens.heading),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback({required this.icon, required this.tokens});

  final IconData icon;
  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tokens.surfaceSoft,
            Color.alphaBlend(
              tokens.accentBright.withValues(alpha: 0.22),
              tokens.surfaceSoft,
            ),
          ],
        ),
      ),
      child: Icon(icon, size: 24, color: tokens.heading),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.message,
    required this.tokens,
    this.messageKey,
    this.action,
  });

  final IconData icon;
  final String message;
  final NsColors tokens;
  final Key? messageKey;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        children: [
          Icon(icon, size: 34, color: tokens.muted),
          const SizedBox(height: 12),
          Text(
            message,
            key: messageKey,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({super.key, required this.filter});

  final _WardFilter filter;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final title = switch (filter) {
      _WardFilter.all => strings.aroundWardEmpty,
      _WardFilter.active => strings.myReportsFilterActive,
      _WardFilter.resolved => strings.myReportsFilterResolved,
    };

    return Container(
      key: const Key('around-ward-empty'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        children: [
          const NsMascot(
            size: 76,
            mood: NsMascotMood.curious,
            look: Offset(0, 0.2),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            strings.aroundWardEmpty,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Three placeholder cards whose blocks breathe while the list loads.
class _LoadingList extends StatefulWidget {
  const _LoadingList();

  @override
  State<_LoadingList> createState() => _LoadingListState();
}

class _LoadingListState extends State<_LoadingList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
    lowerBound: 0.45,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 1;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return FadeTransition(
      opacity: _pulse,
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var index = 0; index < 3; index++) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: tokens.hairline, width: 1),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: tokens.surfaceSoft,
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Bar(widthFactor: 0.85, tokens: tokens),
                          const SizedBox(height: 8),
                          _Bar(widthFactor: 0.5, tokens: tokens),
                          const SizedBox(height: 12),
                          _Bar(widthFactor: 0.3, tokens: tokens, height: 16),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.widthFactor,
    required this.tokens,
    this.height = 10,
  });

  final double widthFactor;
  final NsColors tokens;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: tokens.surfaceSoft,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
  }
}

(String, NsChipTone) _statusStyle(String status, AppStrings strings) {
  return switch (status) {
    SubmittedReport.statusPending => (
      strings.reportStatusPending,
      NsChipTone.muted,
    ),
    SubmittedReport.statusUnderReview => (
      strings.reportStatusUnderReview,
      NsChipTone.sky,
    ),
    SubmittedReport.statusAssigned => (
      strings.reportStatusAssigned,
      NsChipTone.sky,
    ),
    SubmittedReport.statusAccepted => (
      strings.reportStatusAccepted,
      NsChipTone.green,
    ),
    SubmittedReport.statusResolved => (
      strings.reportStatusResolved,
      NsChipTone.green,
    ),
    SubmittedReport.statusDisputed => (
      strings.reportStatusDisputed,
      NsChipTone.sun,
    ),
    SubmittedReport.statusRejected => (
      strings.reportStatusRejected,
      NsChipTone.sun,
    ),
    SubmittedReport.statusCancelled => (
      strings.reportStatusCancelled,
      NsChipTone.muted,
    ),
    _ => (strings.reportStatusSubmitted, NsChipTone.sun),
  };
}

String _relativeTime(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  return '${time.day}/${time.month}';
}
