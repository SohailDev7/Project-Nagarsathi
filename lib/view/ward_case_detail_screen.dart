import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../viewmodel/ward_triage_view_model.dart';
import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/municipality.dart';
import '../model/official_comment.dart';
import '../model/report_progress.dart';
import '../repo/ward_triage_service.dart';
import '../model/ward_triage_decision.dart';
import '../model/ward_zone.dart';
import '../repo/field_worker_service.dart';
import '../repo/location_service.dart';
import '../repo/ward_zone_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_case_location_map.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_voice_note_player.dart';
import '../widgets/ward_case_updates.dart';

/// One report, everything on one screen (US-25).
///
/// The ward officer sees every attachment the citizen filed - photos, the
/// video clip and the voice note - next to the pinpoint map, the suggested
/// category and either the citizen's callback details or their anonymous
/// status, so the issue can be judged without calling anyone.
///
/// The location section also opens the report on a fullscreen map, so the pin
/// can be checked against the streets around it before triaging.
class WardCaseDetailScreen extends StatefulWidget {
  const WardCaseDetailScreen({
    super.key,
    required this.report,
    required this.viewModel,
    this.locationService = const LocationService(),
    this.wardZoneService,
    this.triageService = const WardTriageService(),
    this.workerService = const FieldWorkerService(),
  });

  final SubmittedReport report;
  final WardTriageViewModel viewModel;

  /// Overridable for tests.
  final LocationService locationService;
  final WardZoneService? wardZoneService;

  /// Reads and writes the field assignment and the internal notes (US-32).
  final WardTriageService triageService;

  /// Looks up the worker account for the worker ID typed in the assign sheet.
  final FieldWorkerService workerService;

  @override
  State<WardCaseDetailScreen> createState() => _WardCaseDetailScreenState();
}

class _WardCaseDetailScreenState extends State<WardCaseDetailScreen> {
  List<String> _landmarks = const [];
  WardZone? _zone;
  final TextEditingController _commentController = TextEditingController();
  List<OfficialComment> _comments = const [];

  @override
  void initState() {
    super.initState();
    _loadLandmarks();
    _loadWardZone();
    _loadComments();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    final comments = await widget.viewModel.loadOfficialComments(
      widget.report.id,
    );
    if (!mounted) return;
    setState(() => _comments = comments);
  }

  /// Posts the typed official comment through the worker, then clears the box
  /// and refreshes the list. The status action stays separate.
  Future<void> _sendComment(SubmittedReport report) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await widget.viewModel.addOfficialComment(
      report.id,
      _commentController.text,
    );
    if (!mounted) return;
    messenger.clearSnackBars();
    if (!ok) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            widget.viewModel.commentError ?? 'Could not add the comment.',
          ),
        ),
      );
      return;
    }
    _commentController.clear();
    messenger.showSnackBar(
      const SnackBar(content: Text('Official comment added.')),
    );
    await _loadComments();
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
      // Boundaries are helpful context, not a requirement: the case still
      // renders when the ward outline cannot be loaded.
    }
  }

  /// Opens the report's pin edge to edge, with the ward outline, the nearest
  /// landmarks and the address carried over from this screen.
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
          body: NsBackground(
            staff: true,
            ambientGlow: true,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: tokens.hairline, width: 1),
                      ),
                      child: Row(
                        children: [
                          NsBackButton(
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Case detail',
                                  style: TextStyle(
                                    fontSize: 18,
                                    height: 1.15,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.4,
                                    color: tokens.heading,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _TrackingChip(
                                  code: report.trackingCode,
                                  onCopy: () => _copyValue(
                                    context,
                                    report.trackingCode,
                                    'Tracking code copied to clipboard.',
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
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _CaseHero(report: report),
                              const SizedBox(height: 14),
                              _StatusTracker(
                                key: const Key('case-status-timeline'),
                                status: report.status,
                              ),
                              const SizedBox(height: 20),
                              _SectionTitle(
                                label: 'Official comments',
                                icon: Icons.forum_rounded,
                                count: _comments.isEmpty
                                    ? null
                                    : '${_comments.length} '
                                          '${_comments.length == 1 ? 'comment' : 'comments'}',
                              ),
                              const SizedBox(height: 10),
                              _buildOfficialComments(report),
                              const SizedBox(height: 20),
                              _SectionTitle(
                                label: 'Evidence',
                                icon: Icons.perm_media_rounded,
                                count: _evidenceCountLabel(report),
                              ),
                              const SizedBox(height: 10),
                              _Evidence(
                                report: report,
                                locationService: widget.locationService,
                              ),
                              const SizedBox(height: 20),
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
                              const SizedBox(height: 20),
                              _SectionTitle(
                                label: 'Citizen',
                                icon: Icons.person_rounded,
                                trailing: NsChip(
                                  label: report.isAnonymousCitizen
                                      ? 'Anonymous'
                                      : 'Contactable',
                                  tone: report.isAnonymousCitizen
                                      ? NsChipTone.muted
                                      : NsChipTone.green,
                                  compact: true,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _CitizenCard(report: report),
                              const SizedBox(height: 20),
                              _SectionTitle(
                                label: 'Field assignment',
                                icon: Icons.engineering_rounded,
                                trailing: report.hasFieldAssignment
                                    ? _SectionAction(
                                        label: 'Change',
                                        icon: Icons.edit_rounded,
                                        onTap: () => _openAssign(report),
                                      )
                                    : null,
                              ),
                              const SizedBox(height: 10),
                              WardFieldAssignmentCard(
                                report: report,
                                onAssign: () => _openAssign(report),
                              ),
                              if (report.hasResolutionPhotos ||
                                  (report.resolutionNote ?? '')
                                      .trim()
                                      .isNotEmpty) ...[
                                const SizedBox(height: 14),
                                _ResolutionProofCard(report: report),
                              ],
                              const SizedBox(height: 20),
                              _SectionTitle(
                                label: 'Updates',
                                icon: Icons.campaign_rounded,
                                count: report.progressNotes.isEmpty
                                    ? null
                                    : '${report.progressNotes.length}',
                              ),
                              const SizedBox(height: 10),
                              WardCaseUpdatesCard(
                                report: report,
                                viewModel: widget.viewModel,
                                service: widget.triageService,
                              ),
                              if (canTriage) ...[
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  key: const Key('case-extend-sla-btn'),
                                  onPressed: () => _openExtendSla(report),
                                  icon: const Icon(Icons.update_rounded, size: 18),
                                  label: const Text('Issue SLA extension notice'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // The next triage step stays pinned so the officer never
                  // has to scroll past the evidence to act on it.
                  if (showActionBar)
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        border: Border(
                          top: BorderSide(color: tokens.hairline, width: 1),
                        ),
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
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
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
                                    size: 15,
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Rejected · ${_rejectionLabel(report)}',
                                      key: const Key('case-rejection-reason'),
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.25,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.heading,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if ((report.rejectionNote ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  report.rejectionNote!.trim(),
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: tokens.muted,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                key: const Key('triage-reopen-btn'),
                                onPressed: updating
                                    ? null
                                    : () => _reopen(report),
                                icon: const Icon(Icons.undo_rounded, size: 18),
                                label: const Text('Reopen report'),
                              ),
                            ] else if (action != null || canTriage) ...[
                              if (report.status ==
                                  SubmittedReport.statusReported)
                                FilledButton.icon(
                                  key: const Key('triage-accept-btn'),
                                  onPressed: updating
                                      ? null
                                      : () => _accept(report),
                                  icon: updating
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.verified_rounded,
                                          size: 18,
                                        ),
                                  label: const Text('Accept Report'),
                                )
                              else if (report.status ==
                                      SubmittedReport.statusUnderReview ||
                                  report.status == SubmittedReport.statusAccepted)
                                FilledButton.icon(
                                  key: const Key('triage-assign-btn'),
                                  onPressed: updating
                                      ? null
                                      : () => _openAssign(report),
                                  icon: const Icon(
                                    Icons.engineering_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Assign to field worker'),
                                )
                              else if (action != null)
                                FilledButton.icon(
                                  key: action.buttonKey,
                                  onPressed: updating
                                      ? null
                                      : () => _advance(report, action),
                                  icon: updating
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Icon(action.icon, size: 18),
                                  label: Text(action.label),
                                ),
                              if (report.status !=
                                  SubmittedReport.statusResolved) ...[
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        key: const Key('triage-reassign-btn'),
                                        onPressed: updating
                                            ? null
                                            : () => _openReassign(report),
                                        icon: const Icon(
                                          Icons.swap_horiz_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Reassign Ward'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        key: const Key('triage-reject-btn'),
                                        onPressed: updating
                                            ? null
                                            : () => _openReject(report),
                                        icon: const Icon(
                                          Icons.block_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Reject Report'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openExtendSla(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final result = await showModalBottomSheet<({int hours, String reason})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ExtendSlaSheet(),
    );

    if (result == null || !mounted) return;

    final base = report.createdAt.add(const Duration(hours: 48));
    final extendedUntil = (base.isAfter(DateTime.now()) ? base : DateTime.now())
        .add(Duration(hours: result.hours));

    try {
      await widget.triageService.extendSla(
        reportId: report.id,
        extendedUntil: extendedUntil,
        reason: result.reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('SLA extension notice published.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not extend SLA: $error')),
      );
    }
  }

  /// Official comment list and composer. Staff comments go through the worker,
  /// so a status update and a comment stay separate paths.
  Widget _buildOfficialComments(SubmittedReport report) {
    final tokens = NsColors.of(context);
    final commenting = widget.viewModel.isCommenting(report.id);
    final error = widget.viewModel.commentError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_comments.isEmpty)
          NsCard(
            key: const Key('case-comments-empty'),
            padding: const EdgeInsets.all(14),
            child: Text(
              'No official comments yet. Comments you add here are saved on '
              'the report and the citizen is notified.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          )
        else
          for (final comment in _comments) ...[
            NsCard(
              key: Key('case-comment-${comment.id}'),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_rounded,
                        size: 14,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          comment.authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: tokens.heading,
                          ),
                        ),
                      ),
                      Text(
                        _commentTime(comment.createdAt),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    comment.text,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        NsCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('case-comment-field'),
                controller: _commentController,
                enabled: !commenting,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: 'Write an official comment for this report…',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
              const SizedBox(height: 8),
              if (error != null) ...[
                Text(
                  error,
                  key: const Key('case-comment-error'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              FilledButton.icon(
                key: const Key('case-comment-send'),
                onPressed: commenting ? null : () => _sendComment(report),
                icon: commenting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: const Text('Add official comment'),
              ),
              const SizedBox(height: 6),
              Text(
                'The citizen gets a notification with this excerpt.',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _commentTime(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} $hour:$minute';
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
    final ok = await widget.viewModel.updateReportStatus(
      report.id,
      action.nextStatus,
    );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? action.successMessage
              : (widget.viewModel.actionError ??
                    'Could not update report status.'),
        ),
      ),
    );
    // Stay on the case so the officer sees the new status and can keep
    // working (assign, start work, post an update).
  }

  Future<void> _accept(SubmittedReport report) async {
    final ok = await widget.viewModel.acceptReport(report.id);
    await _finish(ok, 'Report accepted. The citizen was told.');
  }

  Future<void> _reopen(SubmittedReport report) async {
    final ok = await widget.viewModel.reopenReport(report.id);
    await _finish(ok, 'Report reopened and back in the ward queue.');
  }

  /// Shows the outcome of one triage write and keeps the case open, unless
  /// the case has left this officer's queue (`close`).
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

  /// Opens the sheet that picks the team and the worker ID (US-32).
  Future<void> _openAssign(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final result = await showWardAssignSheet(
      context,
      category: report.category,
      currentTeam: MaintenanceTeam.tryFromKey(report.assignedTeam),
      currentWorkerId: report.assignedWorkerId ?? '',
      workerService: widget.workerService,
    );
    if (result == null || !mounted) return;
    final ok = await widget.viewModel.assignToField(
      reportId: report.id,
      team: result.team,
      workerId: result.workerId,
      note: result.note,
    );
    await _finish(ok, 'Report assigned. The citizen was told.');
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
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      messenger.showSnackBar(
        const SnackBar(content: Text('This report has no ward yet.')),
      );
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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

/// Chip tone for a report's urgency, shared by the queue and the case screen.
NsChipTone reportPriorityTone(ReportPriority priority) => switch (priority) {
  ReportPriority.critical => NsChipTone.sun,
  ReportPriority.high => NsChipTone.sun,
  ReportPriority.medium => NsChipTone.sky,
  ReportPriority.low => NsChipTone.green,
};

/// Label and tone shown for a report status.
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
  _ => (label: 'Reported', tone: NsChipTone.muted),
};

/// Next triage step for a status, or null once the case is closed.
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
  SubmittedReport.statusUnderReview || SubmittedReport.statusAccepted => (
    buttonKey: const Key('triage-assign-btn'),
    nextStatus: SubmittedReport.statusAssigned,
    label: 'Assign to field worker',
    icon: Icons.engineering_rounded,
    successMessage: 'Report assigned to field team.',
  ),
  // Assigned and in-progress work is started and finished by the worker,
  // never by the ward officer. The officer only approves the finished work.
  SubmittedReport.statusResolvedPending => (
    buttonKey: const Key('triage-approve-resolution-btn'),
    nextStatus: SubmittedReport.statusResolved,
    label: 'Approve resolution',
    icon: Icons.task_alt_rounded,
    successMessage: 'Resolution approved. The report is resolved.',
  ),
  _ => null,
};

/// The official reason a report was rejected, as the citizen sees it.
String _rejectionLabel(SubmittedReport report) {
  final reason = TriageRejectionReason.tryFromWire(report.rejectionReason);
  return reason?.label ?? 'No reason recorded';
}

/// Asks the officer for the official rejection reason and an optional note.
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
      padding: EdgeInsets.fromLTRB(22, 4, 22, 20 + insets.bottom),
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
              style: TextStyle(fontSize: 13, height: 1.35, color: tokens.muted),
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
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _reason == reason
                          ? tokens.mint
                          : tokens.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _reason == reason
                            ? Theme.of(context).colorScheme.primary
                            : tokens.border,
                        width: 1.4,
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
                                  fontSize: 12,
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
            FilledButton(
              key: const Key('reject-confirm-btn'),
              onPressed: _reason == null
                  ? null
                  : () =>
                        Navigator.of(context)
                            .pop((reason: _reason!, note: _note.text.trim())),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Reject report'),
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

/// Asks for the destination ward and a transfer note.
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
      padding: EdgeInsets.fromLTRB(22, 4, 22, 20 + insets.bottom),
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
              style: TextStyle(fontSize: 13, height: 1.35, color: tokens.muted),
            ),
            const SizedBox(height: 14),
            Text(
              'DESTINATION WARD',
              style: TextStyle(
                fontSize: 10.5,
                letterSpacing: 0.7,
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
                  fontSize: 12,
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
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('reassign-confirm-btn'),
              onPressed: canMove
                  ? () =>
                        Navigator.of(context)
                            .pop((toWard: _toWard!, note: _note.text.trim()))
                  : null,
              child: Text(
                _toWard == null ? 'Reassign ward' : 'Move to Ward $_toWard',
              ),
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

/// Short count for the Evidence heading, or null when nothing was attached.
String? _evidenceCountLabel(SubmittedReport report) {
  final total =
      report.photoUrls.length +
      (report.hasVideo ? 1 : 0) +
      (report.hasVoiceNote ? 1 : 0);
  if (total == 0) return null;
  return '$total ${total == 1 ? 'item' : 'items'}';
}

// ── Sections ────────────────────────────────────────────────────────────────

/// The case at a glance: category, urgency, the citizen's words and the three
/// numbers an officer checks first, on a soft mint gradient.
class _CaseHero extends StatelessWidget {
  const _CaseHero({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      key: const Key('case-hero'),
      margin: const EdgeInsets.only(bottom: NsTokens.cardDepth),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(NsTokens.cardRadius),
        border: Border.all(color: tokens.border, width: NsTokens.borderWidth),
        color: tokens.surface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: tokens.accentText.withValues(alpha: 0.35),
                    width: 1.4,
                  ),
                ),
                child: Icon(
                  report.category.icon,
                  size: 25,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SUGGESTED CATEGORY',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      report.category.label(context.l10n),
                      key: const Key('case-category'),
                      style: TextStyle(
                        fontSize: 18,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                        color: tokens.heading,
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
          const SizedBox(height: 14),
          Text(
            report.description,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
          if (report.quickTags.isNotEmpty) ...[
            const SizedBox(height: 10),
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
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _StatTile(
                  icon: Icons.thumb_up_alt_rounded,
                  value: '${report.upvoteCount}',
                  label: 'Upvotes',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  icon: Icons.event_rounded,
                  value: _filedOn(report.createdAt),
                  label: 'Filed',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StatTile(
                  icon: Icons.where_to_vote_rounded,
                  value: report.ward == null ? '—' : 'Ward ${report.ward}',
                  label: 'Ward',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _filedOn(DateTime value) {
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      decoration: BoxDecoration(
        color: tokens.surface.withValues(alpha: isDark ? 0.55 : 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.border.withValues(alpha: 0.85),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: tokens.accentText),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.1,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 8.6,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reported → Review → Assigned → Resolved, with everything up to the current
/// stage lit so an officer sees at a glance how far the case has travelled.
class _StatusTracker extends StatelessWidget {
  const _StatusTracker({super.key, required this.status});

  final String status;

  static const _steps = <({String status, String label, IconData icon})>[
    (
      status: SubmittedReport.statusReported,
      label: 'Reported',
      icon: Icons.flag_rounded,
    ),
    (
      status: SubmittedReport.statusUnderReview,
      label: 'Review',
      icon: Icons.search_rounded,
    ),
    (
      status: SubmittedReport.statusAssigned,
      label: 'Assigned',
      icon: Icons.engineering_rounded,
    ),
    (
      status: SubmittedReport.statusInProgress,
      label: 'In progress',
      icon: Icons.construction_rounded,
    ),
    (
      status: SubmittedReport.statusResolved,
      label: 'Resolved',
      icon: Icons.task_alt_rounded,
    ),
  ];

  int get _current {
    if (status == SubmittedReport.statusResolvedPending) {
      return _steps.length - 2;
    }
    for (var index = 0; index < _steps.length; index++) {
      if (_steps[index].status == status) return index;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final current = _current;
    final closed = current == _steps.length - 1;
    final next = caseNextAction(status)?.label;

    return NsCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
      radius: 20,
      depth: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.route_rounded, size: 16, color: tokens.accentText),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Progress',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
              NsChip(
                label: closed
                    ? 'Closed'
                    : 'Step ${current + 1} of ${_steps.length}',
                compact: true,
                tone: closed ? NsChipTone.green : NsChipTone.muted,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var index = 0; index < _steps.length; index++)
                Expanded(
                  child: _StepNode(
                    step: _steps[index],
                    index: index,
                    current: current,
                    last: index == _steps.length - 1,
                  ),
                ),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: tokens.hairline, width: 1),
              ),
              child: Row(
                children: [
                  Icon(Icons.bolt_rounded, size: 14, color: tokens.accentText),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Next: $next',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepNode extends StatelessWidget {
  const _StepNode({
    required this.step,
    required this.index,
    required this.current,
    required this.last,
  });

  final ({String status, String label, IconData icon}) step;
  final int index;
  final int current;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final done = index < current;
    final active = index == current;

    return Column(
      children: [
        SizedBox(
          height: 30,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  Expanded(
                    child: index == 0
                        ? const SizedBox.shrink()
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            height: 3.4,
                            color: index <= current
                                ? tokens.accentText
                                : tokens.hairline,
                          ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(
                    child: last
                        ? const SizedBox.shrink()
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 260),
                            height: 3.4,
                            color: index < current
                                ? tokens.accentText
                                : tokens.hairline,
                          ),
                  ),
                ],
              ),
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done
                      ? AppColors.primary
                      : active
                      ? tokens.mint
                      : tokens.surfaceSoft,
                  border: Border.all(
                    color: done
                        ? AppColors.primaryDark
                        : active
                        ? tokens.accentText
                        : tokens.border,
                    width: active ? 2 : 1.4,
                  ),
                  boxShadow: null,
                ),
                child: Icon(
                  done ? Icons.check_rounded : step.icon,
                  size: 14,
                  color: done
                      ? AppColors.forest
                      : active
                      ? tokens.accentText
                      : tokens.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          step.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 9.5,
            height: 1.1,
            fontWeight: FontWeight.w700,
            color: active || done ? tokens.heading : tokens.muted,
          ),
        ),
      ],
    );
  }
}

class _Evidence extends StatelessWidget {
  const _Evidence({required this.report, required this.locationService});

  final SubmittedReport report;
  final LocationService locationService;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final hasAnything =
        report.photoUrls.isNotEmpty || report.hasVideo || report.hasVoiceNote;

    if (!hasAnything) {
      return NsCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          'The citizen did not attach any photos, video or voice note.',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: tokens.muted,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (report.photoUrls.isNotEmpty) ...[
          _MediaLabel(
            label:
                '${report.photoUrls.length} '
                '${report.photoUrls.length == 1 ? 'photo' : 'photos'}',
            icon: Icons.photo_library_rounded,
          ),
          const SizedBox(height: 8),
          SizedBox(
            key: const Key('case-photo-gallery'),
            height: 140,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: report.photoUrls.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => _CasePhoto(
                key: Key('case-photo-$index'),
                url: report.photoUrls[index],
                index: index,
              ),
            ),
          ),
          Row(
            children: [
              Icon(Icons.touch_app_rounded, size: 13, color: tokens.muted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  'Tap a photo to open it full size.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (report.hasVideo) ...[
          _MediaLabel(label: 'Video clip', icon: Icons.videocam_rounded),
          const SizedBox(height: 8),
          _CaseVideoPlayer(
            key: const Key('case-video-player'),
            url: report.videoUrl!,
          ),
          const SizedBox(height: 12),
        ],
        if (report.hasVoiceNote) ...[
          _MediaLabel(label: 'Voice note', icon: Icons.mic_rounded),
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
      return NsCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.location_off_rounded, size: 20, color: tokens.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'This report has no map pin.',
                key: const Key('case-no-pin'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairline, width: 1),
          ),
          child: NsCaseLocationMap(
            latitude: latitude,
            longitude: longitude,
            zone: zone,
          ),
        ),
        const SizedBox(height: 10),
        NsCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _InfoRow(
                icon: Icons.my_location_rounded,
                label: 'Pin',
                value: coordinateText,
                valueKey: const Key('case-coordinates'),
                onCopy: () {
                  Clipboard.setData(ClipboardData(text: coordinateText));
                  HapticFeedback.selectionClick();
                  _toast(context, 'Coordinates copied to clipboard.');
                },
              ),
              const SizedBox(height: 10),
              _InfoRow(
                icon: Icons.signpost_rounded,
                label: 'Nearest landmark',
                value: landmarks.isEmpty
                    ? 'No landmark name available offline'
                    : landmarks.join(' · '),
                valueKey: const Key('case-landmark'),
              ),
              if (report.locationLabel != null &&
                  report.locationLabel!.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                _InfoRow(
                  icon: Icons.place_rounded,
                  label: 'Address',
                  value: report.locationLabel!,
                ),
              ],
              const SizedBox(height: 10),
              _InfoRow(
                icon: Icons.where_to_vote_rounded,
                label: 'Ward',
                value: report.ward == null
                    ? 'Not set'
                    : 'Ward ${report.ward}'
                          '${zone == null ? '' : ' · boundary drawn on map'}',
              ),
            ],
          ),
        ),
      ],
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
      return NsCard(
        key: const Key('case-citizen-anonymous'),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(13),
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
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: NsChip(
                      label: 'Anonymous citizen',
                      tone: NsChipTone.muted,
                      compact: true,
                      icon: Icons.person_off_rounded,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'The citizen chose not to share their identity or contact '
                    'details with the ward.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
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

    return NsCard(
      key: const Key('case-citizen-contact'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _CitizenAvatar(name: name),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Citizen' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Filed this report from a signed-in account.',
                      maxLines: 2,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.3,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(color: tokens.hairline, height: 1),
          const SizedBox(height: 12),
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
          const SizedBox(height: 10),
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
          if (nothingShared || email.isEmpty) ...[
            const SizedBox(height: 9),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 13, color: tokens.muted),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    nothingShared
                        ? 'The citizen did not share a callback email or phone '
                              'number with the ward.'
                        : 'No email is on file for this report, so email the '
                              'citizen through their phone number instead.',
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.35,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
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

/// Section heading with a tinted icon tile, an optional count and an optional
/// action such as the fullscreen map shortcut.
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
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: tokens.mint,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: tokens.border, width: 1.1),
          ),
          child: Icon(icon, size: 15, color: tokens.accentText),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: tokens.heading,
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 6),
          NsChip(label: count!, compact: true, tone: NsChipTone.muted),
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
    return Material(
      color: tokens.mint,
      shape: StadiumBorder(side: BorderSide(color: tokens.border, width: 1.2)),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: tokens.accentText),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The report's tracking code, tappable so it can be pasted into a call note or
/// the ward register without retyping it.
class _TrackingChip extends StatelessWidget {
  const _TrackingChip({required this.code, required this.onCopy});

  final String code;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: tokens.surfaceSoft,
      shape: StadiumBorder(side: BorderSide(color: tokens.border, width: 1.1)),
      child: InkWell(
        onTap: onCopy,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.confirmation_number_rounded,
                size: 12,
                color: tokens.muted,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  code,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: 0.3,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.copy_rounded, size: 11, color: tokens.accentText),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round initials tile so the citizen section reads as a person, not a table.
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
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border, width: 1.3),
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

/// One pill in the citizen card's action row; greyed out when the detail it
/// needs was not shared.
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
      shape: StadiumBorder(
        side: BorderSide(
          color: enabled
              ? tokens.accentText.withValues(alpha: 0.35)
              : tokens.border,
          width: 1.2,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: enabled ? tokens.accentText : tokens.muted,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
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

class _MediaLabel extends StatelessWidget {
  const _MediaLabel({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        Icon(icon, size: 14, color: tokens.muted),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: tokens.muted,
          ),
        ),
      ],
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

  /// Shows a placeholder value in the quieter ink so a missing detail reads as
  /// absent instead of competing with the details that are there.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: tokens.muted),
        const SizedBox(width: 8),
        SizedBox(
          width: 106,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: tokens.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            key: valueKey,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              fontWeight: dimmed ? FontWeight.w700 : FontWeight.w800,
              color: dimmed ? tokens.muted : tokens.heading,
            ),
          ),
        ),
        if (onCopy != null) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: 'Copy',
            child: InkWell(
              onTap: onCopy,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(
                  Icons.copy_rounded,
                  size: 14,
                  color: tokens.accentText,
                ),
              ),
            ),
          ),
        ],
      ],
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

/// Hands a `tel:` or `mailto:` link to the phone's own dialer or mail app, and
/// says so when no app on the device can take it.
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

class _CasePhoto extends StatefulWidget {
  const _CasePhoto({super.key, required this.url, required this.index});

  final String url;
  final int index;

  @override
  State<_CasePhoto> createState() => _CasePhotoState();
}

class _CasePhotoState extends State<_CasePhoto> {
  bool _pressed = false;

  void _open() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              maxScale: 4,
              child: Image.network(widget.url, fit: BoxFit.contain),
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

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return GestureDetector(
      onTap: _open,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: SizedBox(
          width: 186,
          height: 140,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.network(
                  widget.url,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    color: tokens.mint,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: tokens.muted,
                    ),
                  ),
                ),
                Positioned(
                  left: 7,
                  top: 7,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${widget.index + 1}',
                      style: const TextStyle(
                        fontSize: 10,
                        height: 1,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 7,
                  bottom: 7,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.zoom_in_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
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

/// Inline player for the report's short clip, with the same 1.5x switch the
/// voice note offers.
class _CaseVideoPlayer extends StatefulWidget {
  const _CaseVideoPlayer({super.key, required this.url});

  final String url;

  @override
  State<_CaseVideoPlayer> createState() => _CaseVideoPlayerState();
}

class _CaseVideoPlayerState extends State<_CaseVideoPlayer> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _playing = false;
  double _speed = 1;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.url),
      );
      _controller = controller;
      controller.addListener(_onPlayerChanged);
      await controller.initialize();
      if (!mounted) return;
      await controller.setPlaybackSpeed(_speed);
      setState(() => _ready = true);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = 'Video playback is not available on this device.',
      );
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
    } else {
      if (controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play();
    }
  }

  Future<void> _toggleSpeed() async {
    final controller = _controller;
    final next = _speed == 1.5 ? 1.0 : 1.5;
    setState(() => _speed = next);
    if (controller != null && _ready) {
      await controller.setPlaybackSpeed(next);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onPlayerChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final controller = _controller;

    if (_error != null) {
      return NsCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.videocam_off_rounded, size: 20, color: tokens.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: _ready && controller != null
            ? controller.value.aspectRatio
            : 16 / 9,
        child: Container(
          color: Colors.black,
          child: !_ready || controller == null
              ? Center(
                  child: Text(
                    'Preparing clip…',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                )
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    VideoPlayer(controller),
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('case-video-play'),
                        onTap: _togglePlay,
                        child: ColoredBox(
                          color: Colors.black.withValues(
                            alpha: _playing ? 0.0 : 0.24,
                          ),
                          child: Center(
                            child: _playing
                                ? const SizedBox.shrink()
                                : Container(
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
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 6,
                      child: VideoProgressIndicator(
                        controller,
                        allowScrubbing: true,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        colors: VideoProgressColors(
                          playedColor: AppColors.primary,
                          bufferedColor: Colors.white24,
                          backgroundColor: Colors.white12,
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const Key('case-video-speed'),
                          onTap: _toggleSpeed,
                          borderRadius: BorderRadius.circular(999),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _speed == 1.5 ? '1.5x' : '1x',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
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

/// Proof photos and note the assigned worker uploaded when marking the job
/// resolved. The officer checks them before approving.
class _ResolutionProofCard extends StatelessWidget {
  const _ResolutionProofCard({required this.report});

  final SubmittedReport report;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final photos = report.resolutionPhotos;
    final note = (report.resolutionNote ?? '').trim();

    return NsCard(
      key: const Key('case-resolution-proof'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      radius: 18,
      depth: 3,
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
                  'Worker resolution proof',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.25,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          if (photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 120,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) => ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    photos[index],
                    key: Key('case-resolution-photo-$index'),
                    width: 140,
                    height: 120,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 140,
                      height: 120,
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
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExtendSlaSheet extends StatefulWidget {
  const _ExtendSlaSheet();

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
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Issue SLA extension notice',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final hours in const [24, 48, 72])
                ChoiceChip(
                  label: Text('+$hours hours'),
                  selected: _selectedHours == hours,
                  onSelected: (_) => setState(() => _selectedHours = hours),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonController,
            maxLines: 3,
            maxLength: 280,
            decoration: InputDecoration(
              labelText: 'Formal extension reason',
              hintText: 'e.g. Awaiting equipment dispatch from central depot.',
              errorText: _errorText,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _submit,
            child: const Text('Confirm SLA Extension'),
          ),
        ],
      ),
    );
  }
}
