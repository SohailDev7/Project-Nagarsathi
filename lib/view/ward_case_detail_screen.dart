import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../constants/image_compress.dart';
import '../model/civic_report.dart';
import '../model/municipality.dart';
import '../model/report_progress.dart';
import '../model/ward_sla.dart';
import '../model/ward_triage_decision.dart';
import '../model/ward_zone.dart';
import '../repo/location_service.dart';
import '../repo/report_summary_service.dart';
import '../repo/ward_triage_service.dart';
import '../repo/ward_zone_service.dart';
import '../viewmodel/ward_triage_view_model.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_case_location_map.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_voice_note_player.dart';
import '../widgets/ns_ward_notice_card.dart';
import '../widgets/ward_case_updates.dart';

enum _CaseSection { overview, notices, team }

/// Redesigned Apple-HIG ward officer case detail screen.
///
/// Key UX improvements:
/// - Clean grouped navigation toolbar with overflow `More` menu.
/// - Compact Civic Docket Hero + live SLA gauge & quick action pills
///   (`Extend SLA`, `Post Notice`, `Assign`) always visible above the fold.
/// - Segmented views (`Overview`, `Notices`, `Team`) eliminate the endless
///   vertical scroll while keeping Evidence, Map, and Citizen Contact on the
///   default view.
/// - Responsive 2-column layout on regular widths (`>= 720 dp`).
/// - Duplicate Official Comment feature removed in favor of unified Public
///   Notices (`progressNotes`).
class WardCaseDetailScreen extends StatefulWidget {
  const WardCaseDetailScreen({
    super.key,
    required this.report,
    required this.viewModel,
    this.locationService = const LocationService(),
    this.wardZoneService,
    this.triageService = const WardTriageService(),
  });

  final SubmittedReport report;
  final WardTriageViewModel viewModel;
  final LocationService locationService;
  final WardZoneService? wardZoneService;
  final WardTriageService triageService;

  @override
  State<WardCaseDetailScreen> createState() => _WardCaseDetailScreenState();
}

class _WardCaseDetailScreenState extends State<WardCaseDetailScreen> {
  List<String> _landmarks = const [];
  WardZone? _zone;
  _CaseSection _section = _CaseSection.overview;
  bool _focusNoticeComposer = false;
  Timer? _slaTicker;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadLandmarks();
    _loadWardZone();
    _slaTicker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _slaTicker?.cancel();
    super.dispose();
  }

  Future<void> _loadLandmarks() async {
    final latitude = widget.report.latitude;
    final longitude = widget.report.longitude;
    if (latitude == null || longitude == null) return;
    final landmarks = await widget.locationService.nearbyLandmarks(
      latitude,
      longitude,
      limit: 3,
    );
    if (!mounted || landmarks.isEmpty) return;
    setState(() => _landmarks = landmarks);
  }

  Future<void> _loadWardZone() async {
    final ward = widget.report.ward;
    if (ward == null) return;
    try {
      final service = widget.wardZoneService ?? WardZoneService.instance;
      final zones = await service.loadActive(
        Municipality.fromValue(widget.report.municipality),
      );
      WardZone? match;
      for (final zone in zones) {
        if (zone.ward == ward) {
          match = zone;
          break;
        }
      }
      if (!mounted || match == null) return;
      setState(() => _zone = match);
    } catch (_) {
      // Boundaries are helpful context, not required for case triage.
    }
  }

  void _openMap(SubmittedReport report) {
    final latitude = report.latitude;
    final longitude = report.longitude;
    if (latitude == null || longitude == null) return;
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => CaseLocationMapScreen(
          latitude: latitude,
          longitude: longitude,
          zone: _zone,
          subtitle: '${report.trackingCode} · Ward ${report.ward ?? '-'}',
          ward: report.ward,
          address: report.locationLabel,
          landmarks: _landmarks,
        ),
      ),
    );
  }

  void _jumpToNotices({bool focusComposer = false}) {
    HapticFeedback.selectionClick();
    setState(() {
      _section = _CaseSection.notices;
      _focusNoticeComposer = focusComposer;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final report = widget.viewModel.filteredReports.firstWhere(
          (item) => item.id == widget.report.id,
          orElse: () => widget.report,
        );
        final updating = widget.viewModel.isUpdating(report.id);
        final status = caseStatusMeta(report.status);
        final action = caseNextAction(report.status);
        final canTriage =
            !report.isCancelled &&
            !report.isRejected &&
            report.status != SubmittedReport.statusResolved;
        final showActionBar =
            action != null ||
            canTriage ||
            report.isRejected ||
            widget.viewModel.actionError != null;

        return Scaffold(
          backgroundColor: tokens.background,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildToolbar(context, report, status, canTriage, updating),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 720;
                      if (isWide) {
                        return _buildWideBody(
                          context,
                          report,
                          canTriage,
                        );
                      }
                      return _buildCompactBody(
                        context,
                        report,
                        canTriage,
                      );
                    },
                  ),
                ),
                if (showActionBar)
                  _buildBottomActionBar(
                    context,
                    report,
                    action,
                    canTriage,
                    updating,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildToolbar(
    BuildContext context,
    SubmittedReport report,
    ({String label, NsChipTone tone}) status,
    bool canTriage,
    bool updating,
  ) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      decoration: BoxDecoration(
        color: tokens.background,
        border: Border(
          bottom: BorderSide(color: tokens.hairline.withValues(alpha: 0.45)),
        ),
      ),
      child: Row(
        children: [
          NsBackButton(onPressed: () => Navigator.of(context).maybePop()),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Case detail',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.35,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 2),
                GestureDetector(
                  onTap: () => _copyValue(
                    context,
                    report.trackingCode,
                    'Tracking code copied to clipboard.',
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          report.trackingCode,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: 0.3,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.copy_rounded,
                        size: 12,
                        color: tokens.accentText,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          NsChip(
            key: const Key('case-detail-status'),
            label: status.label,
            tone: status.tone,
            compact: true,
          ),
          SizedBox(
            width: 44,
            height: 44,
            child: PopupMenuButton<String>(
              key: const Key('case-more-menu'),
              tooltip: 'More actions',
              icon: Icon(Icons.more_horiz_rounded, color: tokens.heading),
              onSelected: (value) {
                switch (value) {
                  case 'extend_sla':
                    _openExtendSla(report);
                  case 'reassign':
                    _openReassign(report);
                  case 'reject':
                    _openReject(report);
                  case 'copy_code':
                    _copyValue(
                      context,
                      report.trackingCode,
                      'Tracking code copied to clipboard.',
                    );
                  case 'map':
                    _openMap(report);
                }
              },
              itemBuilder: (_) => [
                if (canTriage)
                  const PopupMenuItem(
                    value: 'extend_sla',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.update_rounded),
                      title: Text('Extend SLA…'),
                    ),
                  ),
                if (report.hasLocation)
                  const PopupMenuItem(
                    value: 'map',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.map_rounded),
                      title: Text('Open Fullscreen Map'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'copy_code',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.copy_rounded),
                    title: Text('Copy Tracking Code'),
                  ),
                ),
                if (canTriage && !updating) ...[
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'reassign',
                    child: ListTile(
                      key: Key('triage-reassign-btn'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.swap_horiz_rounded),
                      title: Text('Reassign Ward…'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'reject',
                    child: ListTile(
                      key: const Key('triage-reject-btn'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.block_rounded,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        'Reject Report…',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactBody(
    BuildContext context,
    SubmittedReport report,
    bool canTriage,
  ) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CaseHero(report: report),
              const SizedBox(height: 12),
              _SlaDocketStrip(
                report: report,
                now: _now,
                canTriage: canTriage,
                onExtendSla: () => _openExtendSla(report),
                onPostNotice: () => _jumpToNotices(focusComposer: true),
                quickAction: _quickActionFor(report),
              ),
              const SizedBox(height: 12),
              _CaseAiSummary(report: report, strings: context.l10n),
              const SizedBox(height: 16),
              _SectionSegmentedControl(
                value: _section,
                noticeCount: report.progressNotes.length,
                onChanged: (next) {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _section = next;
                    _focusNoticeComposer = false;
                  });
                },
              ),
              const SizedBox(height: 16),
              _buildActiveSection(report),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideBody(
    BuildContext context,
    SubmittedReport report,
    bool canTriage,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 340,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 16, 10, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CaseHero(report: report),
                const SizedBox(height: 12),
                _SlaDocketStrip(
                  report: report,
                  now: _now,
                  canTriage: canTriage,
                  onExtendSla: () => _openExtendSla(report),
                  onPostNotice: () => _jumpToNotices(focusComposer: true),
                  quickAction: _quickActionFor(report),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(10, 16, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _CaseAiSummary(report: report, strings: context.l10n),
                const SizedBox(height: 12),
                _SectionSegmentedControl(
                  value: _section,
                  noticeCount: report.progressNotes.length,
                  onChanged: (next) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _section = next;
                      _focusNoticeComposer = false;
                    });
                  },
                ),
                const SizedBox(height: 16),
                _buildActiveSection(report),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActiveSection(SubmittedReport report) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final child = switch (_section) {
      _CaseSection.overview => _buildOverviewSection(report),
      _CaseSection.notices => _buildNoticesSection(report),
      _CaseSection.team => _buildTeamSection(report),
    };

    if (disableAnimations) return child;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      child: KeyedSubtree(key: ValueKey(_section), child: child),
    );
  }

  Widget _buildOverviewSection(SubmittedReport report) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          label: 'Evidence',
          icon: Icons.perm_media_rounded,
          count: _evidenceCountLabel(report),
        ),
        const SizedBox(height: 10),
        _Evidence(report: report),
        if (report.isDisputed ||
            report.hasReopenPhotos ||
            (report.reopenExplanation ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReopenComplaintCard(report: report),
        ],
        const SizedBox(height: 18),
        _SectionTitle(
          label: 'Location',
          icon: Icons.map_rounded,
          trailing: report.hasLocation
              ? _SectionAction(
                  label: 'Fullscreen',
                  icon: Icons.open_in_full_rounded,
                  onTap: () => _openMap(report),
                )
              : null,
        ),
        const SizedBox(height: 10),
        _LocationCard(
          report: report,
          zone: _zone,
          landmarks: _landmarks,
        ),
        const SizedBox(height: 18),
        _SectionTitle(
          label: 'Citizen',
          icon: Icons.person_rounded,
          trailing: NsChip(
            label: report.isAnonymousCitizen ? 'Anonymous' : 'Contactable',
            tone: report.isAnonymousCitizen
                ? NsChipTone.muted
                : NsChipTone.green,
            compact: true,
          ),
        ),
        const SizedBox(height: 10),
        _CitizenCard(report: report),
      ],
    );
  }

  Widget _buildNoticesSection(SubmittedReport report) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (report.isSlaExtended &&
            (report.slaExtensionReason ?? '').trim().isNotEmpty) ...[
          NsSlaExtensionNoticeCard(
            reason: report.slaExtensionReason!.trim(),
            extendedUntil: report.slaExtendedUntil,
          ),
          const SizedBox(height: 12),
        ],
        WardCaseUpdatesCard(
          report: report,
          viewModel: widget.viewModel,
          service: widget.triageService,
          focusComposer: _focusNoticeComposer,
        ),
      ],
    );
  }

  Widget _buildTeamSection(SubmittedReport report) {
    final hasProof =
        report.hasResolutionPhotos ||
        (report.resolutionNote ?? '').trim().isNotEmpty;
    if (!hasProof) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: NsColors.of(context).surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: NsColors.of(context).hairline.withValues(alpha: 0.6),
          ),
        ),
        child: Text(
          'No resolution proof yet. Add photos and a note when you mark the '
          'report resolved.',
          key: const Key('case-proof-empty'),
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            fontWeight: FontWeight.w500,
            color: NsColors.of(context).muted,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_ResolutionProofCard(report: report)],
    );
  }

  /// Slim pinned bottom bar holding ONLY the single primary triage action
  /// (Apple `buttons.md › Style`: keep prominent actions to one per view).
  Widget _buildBottomActionBar(
    BuildContext context,
    SubmittedReport report,
    ({
      Key buttonKey,
      String nextStatus,
      String label,
      IconData icon,
      String successMessage,
    })?
    action,
    bool canTriage,
    bool updating,
  ) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(top: BorderSide(color: tokens.hairline.withValues(alpha: 0.7))),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.viewModel.actionError != null) ...[
              Text(
                widget.viewModel.actionError!,
                key: const Key('case-action-error'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (report.isRejected) ...[
              Row(
                children: [
                  Icon(
                    Icons.block_rounded,
                    size: 16,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Rejected · ${_rejectionLabel(report)}',
                      key: const Key('case-rejection-reason'),
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                ],
              ),
              if ((report.rejectionNote ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  report.rejectionNote!.trim(),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: tokens.muted,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  key: const Key('triage-reopen-btn'),
                  onPressed: updating ? null : () => _reopen(report),
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Reopen report'),
                ),
              ),
            ] else if (action != null)
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  key: action.buttonKey,
                  onPressed: updating ? null : () => _advance(report, action),
                  icon: updating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(action.icon, size: 18),
                  label: Text(
                    action.label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openExtendSla(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final result = await showModalBottomSheet<({int hours, String reason})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ExtendSlaSheet(currentDeadline: report.effectiveSlaDeadline),
    );

    if (result == null || !mounted) return;

    final base = report.effectiveSlaDeadline;
    final extendedUntil = (base.isAfter(DateTime.now()) ? base : DateTime.now())
        .add(Duration(hours: result.hours));

    final ok = await widget.viewModel.extendSla(
      reportId: report.id,
      extendedUntil: extendedUntil,
      reason: result.reason,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'SLA extended and public notice published.'
              : (widget.viewModel.actionError ?? 'Could not extend SLA.'),
        ),
      ),
    );
  }

  /// Top-strip quick action: Approve a new report, start work, or resolve.
  ({String label, IconData icon, VoidCallback onTap})? _quickActionFor(
    SubmittedReport report,
  ) {
    final action = caseNextAction(report.status);
    if (action == null) return null;
    if (report.status == SubmittedReport.statusReported) {
      return (
        label: 'Approve',
        icon: Icons.verified_rounded,
        onTap: () => _approve(report),
      );
    }
    return (
      label: action.nextStatus == SubmittedReport.statusResolved
          ? 'Resolve'
          : 'Start work',
      icon: action.icon,
      onTap: () => _advance(report, action),
    );
  }

  Future<void> _advance(
    SubmittedReport report,
    ({
      Key buttonKey,
      String nextStatus,
      String label,
      IconData icon,
      String successMessage,
    })
    action,
  ) async {
    if (action.nextStatus == SubmittedReport.statusResolved) {
      await _openResolve(report);
      return;
    }
    final ok = await widget.viewModel.updateReportStatus(
      report.id,
      action.nextStatus,
    );
    await _finish(ok, action.successMessage);
  }

  Future<void> _approve(SubmittedReport report) async {
    final action = caseNextAction(report.status);
    if (action == null) return;
    await _advance(report, action);
  }

  Future<void> _reopen(SubmittedReport report) async {
    final ok = await widget.viewModel.reopenReport(report.id);
    await _finish(ok, 'Report reopened and back in the ward queue.');
  }

  Future<void> _finish(
    bool ok,
    String successMessage, {
    bool close = false,
  }) async {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? successMessage
              : (widget.viewModel.actionError ??
                    'Could not update report status.'),
        ),
      ),
    );
    if (ok && close) Navigator.of(context).maybePop();
  }

  Future<void> _openResolve(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final result =
        await showModalBottomSheet<({List<Uint8List> photos, String note})>(
          context: context,
          isScrollControlled: true,
          backgroundColor: NsColors.of(context).surface,
          showDragHandle: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (_) => const _ResolveReportSheet(),
        );
    if (result == null || !mounted) return;
    final ok = await widget.viewModel.resolveReport(
      reportId: report.id,
      photos: result.photos,
      note: result.note,
    );
    await _finish(ok, 'Report marked as resolved. The citizen was told.');
  }

  Future<void> _openReject(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final result =
        await showModalBottomSheet<
          ({TriageRejectionReason reason, String note})
        >(
          context: context,
          isScrollControlled: true,
          backgroundColor: NsColors.of(context).surface,
          showDragHandle: true,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (_) => _RejectReportSheet(ward: report.ward),
        );
    if (result == null || !mounted) return;
    final ok = await widget.viewModel.rejectReport(
      reportId: report.id,
      reason: result.reason,
      note: result.note,
    );
    await _finish(ok, 'Report rejected. The citizen was told the reason.');
  }

  Future<void> _openReassign(SubmittedReport report) async {
    final fromWard = report.ward ?? widget.viewModel.wardNumber;
    if (fromWard == null) {
      _toast(context, 'This report has no ward yet.');
      return;
    }
    HapticFeedback.selectionClick();
    final municipality = Municipality.fromValue(report.municipality);
    final result = await showModalBottomSheet<({int toWard, String note})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ReassignWardSheet(
        fromWard: fromWard,
        wardCount: municipality.wardCount,
      ),
    );
    if (result == null || !mounted) return;
    final ok = await widget.viewModel.reassignReport(
      reportId: report.id,
      fromWard: fromWard,
      toWard: result.toWard,
      note: result.note,
    );
    await _finish(
      ok,
      'Report moved to Ward ${result.toWard}. The citizen was told.',
      close: true,
    );
  }
}

// ── Shared triage metadata ───────────────────────────────────────────────────

NsChipTone reportPriorityTone(ReportPriority priority) => switch (priority) {
  ReportPriority.critical => NsChipTone.sun,
  ReportPriority.high => NsChipTone.sun,
  ReportPriority.medium => NsChipTone.sky,
  ReportPriority.low => NsChipTone.green,
};

({String label, NsChipTone tone}) caseStatusMeta(
  String status,
) => switch (status) {
  SubmittedReport.statusUnderReview => (
    label: 'Under review',
    tone: NsChipTone.sky,
  ),
  SubmittedReport.statusAccepted => (label: 'Accepted', tone: NsChipTone.green),
  SubmittedReport.statusAssigned => (label: 'Assigned', tone: NsChipTone.sun),
  SubmittedReport.statusInProgress => (
    label: 'In progress',
    tone: NsChipTone.sun,
  ),
  SubmittedReport.statusResolvedPending => (
    label: 'Awaiting approval',
    tone: NsChipTone.sky,
  ),
  SubmittedReport.statusRejected => (label: 'Rejected', tone: NsChipTone.sun),
  SubmittedReport.statusResolved => (label: 'Resolved', tone: NsChipTone.green),
  SubmittedReport.statusDisputed => (
    label: 'Disputed / Re-opened',
    tone: NsChipTone.sun,
  ),
  _ => (label: 'Reported', tone: NsChipTone.muted),
};

({
  Key buttonKey,
  String nextStatus,
  String label,
  IconData icon,
  String successMessage,
})?
caseNextAction(String status) => switch (status) {
  SubmittedReport.statusReported => (
    buttonKey: const Key('triage-approve-btn'),
    nextStatus: SubmittedReport.statusUnderReview,
    label: 'Approve (Under review)',
    icon: Icons.verified_rounded,
    successMessage: 'Report approved and moved to Under review.',
  ),
  SubmittedReport.statusUnderReview ||
  SubmittedReport.statusAccepted => (
    buttonKey: const Key('triage-start-btn'),
    nextStatus: SubmittedReport.statusInProgress,
    label: 'Start work',
    icon: Icons.construction_rounded,
    successMessage: 'Work started. The citizen was told.',
  ),
  SubmittedReport.statusAssigned ||
  SubmittedReport.statusInProgress => (
    buttonKey: const Key('triage-resolve-btn'),
    nextStatus: SubmittedReport.statusResolved,
    label: 'Mark as resolved',
    icon: Icons.task_alt_rounded,
    successMessage: 'Report marked as resolved. The citizen was told.',
  ),
  _ => null,
};

String _rejectionLabel(SubmittedReport report) {
  final reason = TriageRejectionReason.tryFromWire(report.rejectionReason);
  return reason?.label ?? 'No reason recorded';
}

String? _evidenceCountLabel(SubmittedReport report) {
  final total = report.photoUrls.length + (report.hasVoiceNote ? 1 : 0);
  if (total == 0) return null;
  return '$total ${total == 1 ? 'item' : 'items'}';
}

// ── Hero & Signature SLA Docket Strip ────────────────────────────────────────

/// Short Yeti AI briefing for the ward officer. On demand: the officer taps
/// Summarize and gets two short lines about the problem and the first action.
class _CaseAiSummary extends StatefulWidget {
  const _CaseAiSummary({required this.report, required this.strings});

  final SubmittedReport report;
  final AppStrings strings;

  @override
  State<_CaseAiSummary> createState() => _CaseAiSummaryState();
}

class _CaseAiSummaryState extends State<_CaseAiSummary> {
  final ReportSummaryService _service = ReportSummaryService.instance;
  bool _loading = false;
  bool _failed = false;
  String? _summary;

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final report = widget.report;
    final summary = await _service.summarize(
      description: report.description,
      categoryLabel: report.category.label(widget.strings),
      priority: report.priority.key,
      ward: report.ward,
      location: report.locationLabel,
      language: widget.strings.languageCode,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _summary = summary;
      _failed = summary == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final summary = _summary;
    final hasSummary = summary != null && !_loading;
    return Container(
      key: const Key('case-ai-summary'),
      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline, width: 0.75),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 13,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Yeti AI summary',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: tokens.heading,
                  ),
                ),
              ),
              if (_loading)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.accentText,
                  ),
                )
              else if (hasSummary)
                _action(
                  key: const Key('case-ai-refresh'),
                  label: 'Refresh',
                  onTap: _load,
                )
              else
                _action(
                  key: const Key('case-ai-summarize'),
                  label: _failed ? 'Retry' : 'Summarize',
                  onTap: _load,
                ),
            ],
          ),
          if (_loading) ...[
            const SizedBox(height: 6),
            Text(
              'Writing a short summary…',
              key: const Key('case-ai-summary-loading'),
              style: TextStyle(fontSize: 12.5, color: tokens.muted),
            ),
          ] else if (hasSummary) ...[
            const SizedBox(height: 6),
            Text(
              summary,
              key: const Key('case-ai-summary-text'),
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: tokens.ink,
              ),
            ),
          ] else if (_failed) ...[
            const SizedBox(height: 6),
            Text(
              'Summary is not available right now.',
              key: const Key('case-ai-summary-failed'),
              style: TextStyle(fontSize: 12.5, color: tokens.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _action({
    required Key key,
    required String label,
    required VoidCallback onTap,
  }) {
    final tokens = NsColors.of(context);
    return TextButton(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        foregroundColor: tokens.accentText,
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
      ),
      child: Text(label),
    );
  }
}

class _CaseHero extends StatelessWidget {
  const _CaseHero({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      key: const Key('case-hero'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  report.category.icon,
                  size: 19,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      report.category.label(context.l10n),
                      key: const Key('case-category'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 19,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '${report.upvoteCount} upvotes',
                        '${report.downvoteCount} downvotes',
                        _filedOn(report.createdAt),
                        if (report.ward != null) 'Ward ${report.ward}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              NsChip(
                label: report.priority.label,
                tone: reportPriorityTone(report.priority),
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            report.description,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              fontWeight: FontWeight.w500,
              color: tokens.ink,
            ),
          ),
          if (report.quickTags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tag in report.quickTags)
                  NsChip(
                    label: tag,
                    tone:
                        (ReportQuickTag.fromValue(tag)?.flagsHighPriority ??
                            false)
                        ? NsChipTone.sun
                        : NsChipTone.muted,
                    compact: true,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  static String _filedOn(DateTime value) {
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

/// Signature Civic Docket SLA Strip: puts live SLA countdown, progress bar,
/// and one-tap officer actions (`Extend SLA`, `Post Notice`, `Assign`) right
/// at the top of the screen so nothing urgent is buried at the bottom.
class _SlaDocketStrip extends StatelessWidget {
  const _SlaDocketStrip({
    required this.report,
    required this.now,
    required this.canTriage,
    required this.onExtendSla,
    required this.onPostNotice,
    this.quickAction,
  });

  final SubmittedReport report;
  final DateTime now;
  final bool canTriage;
  final VoidCallback onExtendSla;
  final VoidCallback onPostNotice;
  final ({String label, IconData icon, VoidCallback onTap})? quickAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final deadline = report.effectiveSlaDeadline;
    final remaining = deadline.difference(now);
    final isOverdue = !report.isSlaCompleted && remaining.isNegative;
    final progress = computeSlaProgress(
      start: report.createdAt,
      deadline: deadline,
      now: now,
      completed: report.isSlaCompleted,
    );

    final (IconData icon, Color fg, Color bg, String label) =
        report.isSlaCompleted
            ? (
                Icons.check_circle_rounded,
                tokens.accentText,
                tokens.mint,
                strings.slaCompletedBadge,
              )
            : isOverdue
            ? (
                Icons.warning_amber_rounded,
                Theme.of(context).colorScheme.error,
                Theme.of(context).colorScheme.error.withValues(alpha: 0.12),
                strings.slaOverdueBadge,
              )
            : report.isSlaExtended
            ? (
                Icons.update_rounded,
                tokens.amberText,
                tokens.amberSurface,
                strings.slaExtendedBadge,
              )
            : (
                Icons.schedule_rounded,
                tokens.skyText,
                tokens.skySurface,
                strings.slaOnTrackBadge,
              );

    return Column(
      key: const Key('case-sla-docket'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 14, color: fg),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  report.isSlaCompleted
                      ? '${report.slaHours}h SLA window'
                      : WardSlaSummary.formatCountdown(remaining, strings),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isOverdue
                        ? Theme.of(context).colorScheme.error
                        : tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          NsSlaProgressBar(
            progress: progress,
            color: fg,
            height: 5,
            semanticLabel: 'SLA progress',
          ),
          if (report.isSlaExtended &&
              (report.slaExtensionReason ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Extended: ${report.slaExtensionReason!.trim()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: tokens.amberText,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (canTriage) ...[
                Expanded(
                  child: _QuickActionPill(
                    key: const Key('case-extend-sla-btn'),
                    icon: Icons.update_rounded,
                    label: 'Extend SLA',
                    tint: tokens.amberText,
                    background: tokens.amberSurface,
                    onTap: onExtendSla,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _QuickActionPill(
                  key: const Key('case-post-notice-shortcut'),
                  icon: Icons.campaign_rounded,
                  label: 'Post Notice',
                  tint: tokens.skyText,
                  background: tokens.skySurface,
                  onTap: onPostNotice,
                ),
              ),
              if (canTriage && quickAction != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickActionPill(
                    key: Key(
                      report.status == SubmittedReport.statusReported
                          ? 'case-quick-approve-btn'
                          : 'case-quick-next-btn',
                    ),
                    icon: quickAction!.icon,
                    label: quickAction!.label,
                    tint: tokens.accentText,
                    background: tokens.mint,
                    onTap: quickAction!.onTap,
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

class _QuickActionPill extends StatelessWidget {
  const _QuickActionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.tint,
    required this.background,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color tint;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: tint),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tint,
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

class _SectionSegmentedControl extends StatelessWidget {
  const _SectionSegmentedControl({
    required this.value,
    required this.noticeCount,
    required this.onChanged,
  });

  final _CaseSection value;
  final int noticeCount;
  final ValueChanged<_CaseSection> onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget segment(_CaseSection section, String label) {
      final selected = value == section;
      return Padding(
        key: Key('case-tab-${section.name}'),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? tokens.heading : tokens.muted,
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<_CaseSection>(
        groupValue: value,
        backgroundColor: isDark
            ? const Color(0xFF1C1C1E)
            : const Color(0xFFE5E5EA),
        thumbColor: isDark ? const Color(0xFF3A3A3C) : Colors.white,
        onValueChanged: (next) {
          if (next != null) onChanged(next);
        },
        children: {
          _CaseSection.overview: segment(_CaseSection.overview, 'Overview'),
          _CaseSection.notices: segment(
            _CaseSection.notices,
            noticeCount > 0 ? 'Notices ($noticeCount)' : 'Notices',
          ),
          _CaseSection.team: segment(_CaseSection.team, 'Proof'),
        },
      ),
    );
  }
}

// ── Section Content Widgets ──────────────────────────────────────────────────

class _Evidence extends StatelessWidget {
  const _Evidence({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final hasAnything = report.photoUrls.isNotEmpty || report.hasVoiceNote;

    if (!hasAnything) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
        ),
        child: Text(
          'No photos or voice note were attached to this report.',
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (report.photoUrls.isNotEmpty) ...[
            SizedBox(
              key: const Key('case-photo-gallery'),
              height: 120,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: report.photoUrls.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) => _CasePhoto(
                  key: Key('case-photo-$index'),
                  url: report.photoUrls[index],
                  index: index,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Tap a photo to zoom full screen.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ],
          if (report.photoUrls.isNotEmpty && report.hasVoiceNote) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: tokens.hairline.withValues(alpha: 0.5)),
            const SizedBox(height: 14),
          ],
          if (report.hasVoiceNote) ...[
            Row(
              children: [
                Icon(Icons.mic_rounded, size: 15, color: tokens.muted),
                const SizedBox(width: 6),
                Text(
                  'Voice note',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            NsVoiceNotePlayer(
              url: report.voiceNoteUrl!,
              duration: report.voiceNoteDurationMs == null
                  ? null
                  : report.voiceNoteDuration,
              waveform: report.voiceNoteWaveform,
            ),
          ],
        ],
      ),
    );
  }
}

class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.report,
    required this.zone,
    required this.landmarks,
  });

  final SubmittedReport report;
  final WardZone? zone;
  final List<String> landmarks;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final latitude = report.latitude;
    final longitude = report.longitude;

    if (latitude == null || longitude == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            Icon(Icons.location_off_rounded, size: 20, color: tokens.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'This report has no map pin.',
                key: const Key('case-no-pin'),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final coordinateText =
        '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NsCaseLocationMap(
            latitude: latitude,
            longitude: longitude,
            zone: zone,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InfoRow(
                  icon: Icons.my_location_rounded,
                  label: 'Coordinates',
                  value: coordinateText,
                  valueKey: const Key('case-coordinates'),
                  onCopy: () => _copyValue(
                    context,
                    coordinateText,
                    'Coordinates copied to clipboard.',
                  ),
                ),
                Divider(height: 16, color: tokens.hairline.withValues(alpha: 0.5)),
                _InfoRow(
                  icon: Icons.signpost_rounded,
                  label: 'Landmark',
                  value: landmarks.isEmpty
                      ? 'No landmark name available offline'
                      : landmarks.join(' · '),
                  valueKey: const Key('case-landmark'),
                ),
                if (report.locationLabel != null &&
                    report.locationLabel!.trim().isNotEmpty) ...[
                  Divider(
                    height: 16,
                    color: tokens.hairline.withValues(alpha: 0.5),
                  ),
                  _InfoRow(
                    icon: Icons.place_rounded,
                    label: 'Address',
                    value: report.locationLabel!,
                  ),
                ],
                Divider(height: 16, color: tokens.hairline.withValues(alpha: 0.5)),
                _InfoRow(
                  icon: Icons.where_to_vote_rounded,
                  label: 'Ward',
                  value: report.ward == null
                      ? 'Not set'
                      : 'Ward ${report.ward}'
                            '${zone == null ? '' : ' · boundary drawn'}',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CitizenCard extends StatelessWidget {
  const _CitizenCard({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    if (report.isAnonymousCitizen) {
      return Container(
        key: const Key('case-citizen-anonymous'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.visibility_off_rounded,
                size: 20,
                color: tokens.muted,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Anonymous citizen',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: tokens.heading,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'The citizen chose not to share identity or callback details with the ward.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.38,
                      fontWeight: FontWeight.w500,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final phone = report.contactPhone?.trim() ?? '';
    final email = report.contactEmail?.trim() ?? '';
    final name = report.authorName?.trim() ?? '';
    final nothingShared = phone.isEmpty && email.isEmpty;

    return Container(
      key: const Key('case-citizen-contact'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _CitizenAvatar(name: name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Citizen' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Signed-in reporter',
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
          const SizedBox(height: 12),
          Divider(height: 1, color: tokens.hairline.withValues(alpha: 0.5)),
          const SizedBox(height: 10),
          _InfoRow(
            icon: Icons.call_rounded,
            label: 'Phone',
            value: phone.isNotEmpty ? phone : 'Not shared',
            valueKey: const Key('case-contact-phone'),
            dimmed: phone.isEmpty,
            onCopy: phone.isEmpty
                ? null
                : () => _copyValue(
                    context,
                    phone,
                    'Phone number copied to clipboard.',
                  ),
          ),
          Divider(height: 14, color: tokens.hairline.withValues(alpha: 0.5)),
          _InfoRow(
            icon: Icons.alternate_email_rounded,
            label: 'Email',
            value: email.isNotEmpty ? email : 'Not shared',
            valueKey: const Key('case-contact-email'),
            dimmed: email.isEmpty,
            onCopy: email.isEmpty
                ? null
                : () => _copyValue(
                    context,
                    email,
                    'Email address copied to clipboard.',
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ContactAction(
                  icon: Icons.call_rounded,
                  label: 'Call',
                  onTap: phone.isEmpty
                      ? null
                      : () => _openContactUri(context, 'tel:$phone'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ContactAction(
                  icon: Icons.mail_rounded,
                  label: 'Email',
                  onTap: email.isEmpty
                      ? null
                      : () => _openContactUri(context, 'mailto:$email'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ContactAction(
                  icon: Icons.copy_all_rounded,
                  label: 'Copy all',
                  onTap: nothingShared
                      ? null
                      : () => _copyValue(
                          context,
                          [
                            if (name.isNotEmpty) name,
                            if (phone.isNotEmpty) phone,
                            if (email.isNotEmpty) email,
                          ].join('\n'),
                          'Citizen contact details copied.',
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.label,
    required this.icon,
    this.count,
    this.trailing,
  });

  final String label;
  final IconData icon;
  final String? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        Icon(icon, size: 17, color: tokens.accentText),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.25,
              color: tokens.heading,
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 6),
          Text(
            count!,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ],
        ?trailing,
      ],
    );
  }
}

class _SectionAction extends StatelessWidget {
  const _SectionAction({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return TextButton.icon(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 36),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        foregroundColor: tokens.accentText,
      ),
      icon: Icon(icon, size: 15),
      label: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _CitizenAvatar extends StatelessWidget {
  const _CitizenAvatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final initials = name
        .split(RegExp(r'\s+'))
        .where((part) => part.trim().isNotEmpty)
        .take(2)
        .map((part) => part.trim()[0].toUpperCase())
        .join();

    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.mint,
        shape: BoxShape.circle,
      ),
      child: initials.isEmpty
          ? Icon(Icons.person_rounded, size: 20, color: tokens.accentText)
          : Text(
              initials,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: tokens.accentText,
              ),
            ),
    );
  }
}

class _ContactAction extends StatelessWidget {
  const _ContactAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final enabled = onTap != null;

    return Material(
      color: enabled ? tokens.mint : tokens.surfaceSoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: enabled ? tokens.accentText : tokens.muted,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: enabled ? tokens.accentText : tokens.muted,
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

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueKey,
    this.onCopy,
    this.dimmed = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final Key? valueKey;
  final VoidCallback? onCopy;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 16, color: tokens.muted),
        const SizedBox(width: 8),
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: tokens.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            key: valueKey,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.35,
              fontWeight: dimmed ? FontWeight.w500 : FontWeight.w600,
              color: dimmed ? tokens.muted : tokens.heading,
            ),
          ),
        ),
        if (onCopy != null)
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              tooltip: 'Copy $label',
              onPressed: onCopy,
              icon: Icon(
                Icons.copy_rounded,
                size: 16,
                color: tokens.accentText,
              ),
            ),
          ),
      ],
    );
  }
}

class _CasePhoto extends StatelessWidget {
  const _CasePhoto({super.key, required this.url, required this.index});

  final String url;
  final int index;

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              maxScale: 4,
              child: Image.network(url, fit: BoxFit.contain),
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return GestureDetector(
      onTap: () => _open(context),
      child: SizedBox(
        width: 156,
        height: 120,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                  color: tokens.surfaceSoft,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.broken_image_outlined,
                    color: tokens.muted,
                  ),
                ),
              ),
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.58),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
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

/// US-41: the citizen's dispute evidence, shown to the ward officer after a
/// resolved report is re-opened.
class _ReopenComplaintCard extends StatelessWidget {
  const _ReopenComplaintCard({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final photos = report.reopenPhotos;
    final note = (report.reopenExplanation ?? '').trim();

    return Container(
      key: const Key('case-reopen-complaint'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.amberSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.amberText.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.restart_alt_rounded, size: 18, color: tokens.amberText),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Citizen re-opened this report',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 124,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) => ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    photos[index],
                    key: Key('case-reopen-photo-$index'),
                    width: 148,
                    height: 124,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 148,
                      height: 124,
                      color: tokens.surfaceSoft,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.broken_image_rounded,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              note,
              key: const Key('case-reopen-explanation'),
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: tokens.ink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Collects 1-5 proof photos and a required note before the ward marks a
/// report resolved. The central worker checks the same rules on the server.
class _ResolveReportSheet extends StatefulWidget {
  const _ResolveReportSheet();

  @override
  State<_ResolveReportSheet> createState() => _ResolveReportSheetState();
}

class _ResolveReportSheetState extends State<_ResolveReportSheet> {
  final _note = TextEditingController();
  final List<Uint8List> _photos = [];
  bool _picking = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    final remaining = WardTriageService.maxResolutionPhotos - _photos.length;
    if (remaining <= 0 || _picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picker = ImagePicker();
      final List<XFile> picked;
      if (source == ImageSource.camera) {
        final shot = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: reportPhotoMaxDimension.toDouble(),
          imageQuality: 85,
        );
        picked = shot == null ? const <XFile>[] : <XFile>[shot];
      } else {
        picked = await picker.pickMultiImage(
          maxWidth: reportPhotoMaxDimension.toDouble(),
          imageQuality: 85,
          limit: remaining,
        );
      }
      for (final file in picked.take(remaining)) {
        final raw = await file.readAsBytes();
        if (raw.isEmpty) continue;
        _photos.add(compressReportImage(raw));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not read the photo.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final note = _note.text.trim();
    final noteValid =
        note.length >= kMinProgressNoteLength &&
        note.length <= WardTriageService.maxResolutionNoteLength;
    final canSubmit =
        _photos.isNotEmpty && noteValid && !_picking;

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 20 + insets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Mark report resolved',
              style: TextStyle(
                fontSize: 20,
                height: 1.2,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Add 1-${WardTriageService.maxResolutionPhotos} proof photos '
              'and a note. The report closes right away and the citizen is told.',
              style: TextStyle(fontSize: 13, height: 1.35, color: tokens.muted),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('resolve-add-gallery'),
                    onPressed: _picking
                        ? null
                        : () => _pick(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('Gallery'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('resolve-add-camera'),
                    onPressed: _picking
                        ? null
                        : () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded, size: 18),
                    label: const Text('Camera'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Photos: ${_photos.length}/${WardTriageService.maxResolutionPhotos}'
              ' · tap a photo to remove it',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 90,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, index) => GestureDetector(
                    key: Key('resolve-photo-$index'),
                    onTap: () => setState(() => _photos.removeAt(index)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _photos[index],
                        width: 90,
                        height: 90,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('resolve-note'),
              controller: _note,
              maxLength: WardTriageService.maxResolutionNoteLength,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Resolution note (required)',
                helperText:
                    'Min $kMinProgressNoteLength characters. Visible to the '
                    'citizen in Feed and Timeline.',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('resolve-confirm'),
              onPressed: canSubmit
                  ? () => Navigator.of(context).pop((
                      photos: List<Uint8List>.unmodifiable(_photos),
                      note: note,
                    ))
                  : null,
              child: const Text('Mark as resolved'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolutionProofCard extends StatelessWidget {
  const _ResolutionProofCard({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final photos = report.resolutionPhotos;
    final note = (report.resolutionNote ?? '').trim();

    return Container(
      key: const Key('case-resolution-proof'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.photo_camera_back_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Resolution proof',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 124,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) => ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    photos[index],
                    key: Key('case-resolution-photo-$index'),
                    width: 148,
                    height: 124,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 148,
                      height: 124,
                      color: tokens.surfaceSoft,
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.broken_image_rounded,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (note.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              note,
              key: const Key('case-resolution-note'),
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: tokens.ink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Bottom Sheets ────────────────────────────────────────────────────────────

class _ExtendSlaSheet extends StatefulWidget {
  const _ExtendSlaSheet({required this.currentDeadline});

  final DateTime currentDeadline;

  @override
  State<_ExtendSlaSheet> createState() => _ExtendSlaSheetState();
}

class _ExtendSlaSheetState extends State<_ExtendSlaSheet> {
  int _selectedHours = 24;
  final _reasonController = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  DateTime get _newDeadline {
    final now = DateTime.now();
    final base = widget.currentDeadline.isAfter(now)
        ? widget.currentDeadline
        : now;
    return base.add(Duration(hours: _selectedHours));
  }

  void _submit() {
    final reason = _reasonController.text.trim();
    if (reason.length < 5) {
      setState(() => _errorText = 'Enter at least 5 characters.');
      return;
    }
    Navigator.of(context).pop((hours: _selectedHours, reason: reason));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final dateFmt = MaterialLocalizations.of(context);
    final preview = dateFmt.formatMediumDate(_newDeadline.toLocal());

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Extend SLA response window',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Publishes a highlighted amber notice to the citizen and Feed.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final hours in const [24, 48, 72])
                  ChoiceChip(
                    label: Text('+$hours hours'),
                    selected: _selectedHours == hours,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedHours = hours);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.amberSurface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.event_available_rounded, size: 16, color: tokens.amberText),
                  const SizedBox(width: 8),
                  Text(
                    'New target date: $preview',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.amberText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _reasonController,
              maxLines: 3,
              maxLength: 280,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                labelText: 'Formal extension reason',
                hintText: 'e.g. Awaiting equipment dispatch from central depot.',
                errorText: _errorText,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _submit,
                child: const Text('Confirm SLA Extension'),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RejectReportSheet extends StatefulWidget {
  const _RejectReportSheet({required this.ward});

  final int? ward;

  @override
  State<_RejectReportSheet> createState() => _RejectReportSheetState();
}

class _RejectReportSheetState extends State<_RejectReportSheet> {
  TriageRejectionReason? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final insets = MediaQuery.viewInsetsOf(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + insets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Reject report',
              style: TextStyle(
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'The citizen gets this reason word for word.',
              style: TextStyle(fontSize: 13.5, height: 1.4, color: tokens.muted),
            ),
            const SizedBox(height: 14),
            for (final reason in TriageRejectionReason.values)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  key: Key('reject-reason-${reason.wire}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _reason = reason);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: _reason == reason
                          ? tokens.mint
                          : tokens.surfaceSoft.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _reason == reason
                            ? Theme.of(context).colorScheme.primary
                            : tokens.hairline,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                reason.label,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.heading,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                reason.citizenMessage,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.35,
                                  color: tokens.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_reason == reason)
                          Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: tokens.accentText,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('reject-note-field'),
              controller: _note,
              maxLength: 200,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note for the citizen (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('reject-confirm-btn'),
                onPressed: _reason == null
                    ? null
                    : () => Navigator.of(context)
                          .pop((reason: _reason!, note: _note.text.trim())),
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                child: const Text('Reject report'),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReassignWardSheet extends StatefulWidget {
  const _ReassignWardSheet({required this.fromWard, required this.wardCount});

  final int fromWard;
  final int wardCount;

  @override
  State<_ReassignWardSheet> createState() => _ReassignWardSheetState();
}

class _ReassignWardSheetState extends State<_ReassignWardSheet> {
  final _note = TextEditingController();
  late final List<({int ward, String label})> _options = transferWardOptions(
    fromWard: widget.fromWard,
    wardCount: widget.wardCount,
  );
  int? _toWard;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String get _selectedLabel {
    for (final option in _options) {
      if (option.ward == _toWard) return option.label;
    }
    return '';
  }

  bool get _noteTooShort => _note.text.trim().length < kMinTransferNoteLength;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final canMove = _toWard != null && !_noteTooShort;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + insets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Reassign ward',
              style: TextStyle(
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'The report leaves your queue and the citizen is told.',
              style: TextStyle(fontSize: 13.5, height: 1.4, color: tokens.muted),
            ),
            const SizedBox(height: 14),
            Text(
              'DESTINATION WARD',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 132,
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in _options)
                      ChoiceChip(
                        key: Key('reassign-ward-${option.ward}'),
                        label: Text('Ward ${option.ward}'),
                        selected: _toWard == option.ward,
                        onSelected: (_) =>
                            setState(() => _toWard = option.ward),
                      ),
                  ],
                ),
              ),
            ),
            if (_selectedLabel.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                _selectedLabel,
                maxLines: 2,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: tokens.muted,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('reassign-note-field'),
              controller: _note,
              maxLength: 300,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Transfer note',
                helperText:
                    'At least $kMinTransferNoteLength characters. '
                    'The citizen reads it.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('reassign-confirm-btn'),
                onPressed: canMove
                    ? () => Navigator.of(context)
                          .pop((toWard: _toWard!, note: _note.text.trim()))
                    : null,
                child: Text(
                  _toWard == null ? 'Reassign ward' : 'Move to Ward $_toWard',
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 44,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.clearSnackBars();
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

void _copyValue(BuildContext context, String value, String message) {
  Clipboard.setData(ClipboardData(text: value));
  HapticFeedback.selectionClick();
  _toast(context, message);
}

Future<void> _openContactUri(BuildContext context, String uri) async {
  try {
    final opened = await launchUrl(
      Uri.parse(uri),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) {
      _toast(context, 'No app on this device can open that link.');
    }
  } catch (_) {
    if (context.mounted) {
      _toast(context, 'No app on this device can open that link.');
    }
  }
}
