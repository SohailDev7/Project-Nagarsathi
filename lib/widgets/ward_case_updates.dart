import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/field_worker.dart';
import '../model/issue_category.dart';
import '../model/report_progress.dart';
import '../repo/field_worker_service.dart';
import '../repo/ward_triage_service.dart';
import '../viewmodel/ward_triage_view_model.dart';
import 'ns_ward_notice_card.dart';

/// Who the ward handed the report to, and the way to change it (US-32).
class WardFieldAssignmentCard extends StatelessWidget {
  const WardFieldAssignmentCard({
    super.key,
    required this.report,
    required this.onAssign,
  });

  final SubmittedReport report;
  final VoidCallback? onAssign;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final team = MaintenanceTeam.tryFromKey(report.assignedTeam);
    final workerId = report.assignedWorkerId?.trim() ?? '';
    final staff = report.assignedStaff?.trim() ?? '';

    return Container(
      key: const Key('case-assignment-card'),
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
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: report.hasFieldAssignment
                      ? tokens.skySurface
                      : tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.engineering_rounded,
                  size: 19,
                  color: report.hasFieldAssignment
                      ? tokens.skyText
                      : tokens.muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  report.hasFieldAssignment
                      ? 'Assigned to field team'
                      : 'Not assigned yet',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (report.hasFieldAssignment) ...[
            if (team != null)
              _AssignmentRow(
                icon: Icons.groups_rounded,
                label: 'Team',
                value: team.label,
                key: const Key('case-assignment-team'),
              ),
            if (workerId.isNotEmpty) ...[
              Divider(height: 16, color: tokens.hairline.withValues(alpha: 0.5)),
              _AssignmentRow(
                icon: Icons.badge_rounded,
                label: 'Worker ID',
                value: 'Worker ID: $workerId',
                key: const Key('case-assignment-worker-id'),
              ),
            ],
            if (staff.isNotEmpty) ...[
              Divider(height: 16, color: tokens.hairline.withValues(alpha: 0.5)),
              _AssignmentRow(
                icon: Icons.person_pin_rounded,
                label: 'Officer',
                value: staff,
                key: const Key('case-assignment-staff'),
              ),
            ],
            if (report.assignedAt != null) ...[
              Divider(height: 16, color: tokens.hairline.withValues(alpha: 0.5)),
              _AssignmentRow(
                icon: Icons.schedule_rounded,
                label: 'Assigned',
                value: 'Assigned ${_formatDate(context, report.assignedAt!)}',
              ),
            ],
          ] else
            Text(
              'Pick a maintenance team and enter a 6-digit worker ID so the work has a clear owner.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          const SizedBox(height: 14),
          if (onAssign != null)
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                key: const Key('case-assign-btn'),
                onPressed: onAssign,
                style: OutlinedButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  side: BorderSide(color: tokens.controlBorder),
                  foregroundColor: tokens.heading,
                ),
                icon: const Icon(Icons.assignment_ind_rounded, size: 18),
                label: Text(
                  report.hasFieldAssignment ? 'Change assignment' : 'Assign',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            )
          else
            Text(
              report.isRejected
                  ? 'Reassign this report to a ward before assigning a field worker.'
                  : report.isCancelled
                  ? 'This report was withdrawn and cannot be assigned.'
                  : 'Accept the report before assigning a field worker.',
              key: const Key('case-assign-unavailable'),
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
        ],
      ),
    );
  }

  static String _formatDate(BuildContext context, DateTime value) =>
      MaterialLocalizations.of(context).formatMediumDate(value.toLocal());
}

class _AssignmentRow extends StatelessWidget {
  const _AssignmentRow({
    super.key,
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
    return Row(
      children: [
        Icon(icon, size: 16, color: tokens.muted),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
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
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: tokens.heading,
            ),
          ),
        ),
      ],
    );
  }
}

/// Asks for the team, a mandatory worker ID and an optional first public note.
/// Returns null when the officer cancels.
Future<({MaintenanceTeam team, String workerId, String note})?>
showWardAssignSheet(
  BuildContext context, {
  required IssueCategory category,
  MaintenanceTeam? currentTeam,
  String currentWorkerId = '',
  FieldWorkerService workerService = const FieldWorkerService(),
}) {
  return showModalBottomSheet<
    ({MaintenanceTeam team, String workerId, String note})
  >(
    context: context,
    isScrollControlled: true,
    backgroundColor: NsColors.of(context).surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _AssignFieldSheet(
      category: category,
      currentTeam: currentTeam,
      currentWorkerId: currentWorkerId,
      workerService: workerService,
    ),
  );
}

class _AssignFieldSheet extends StatefulWidget {
  const _AssignFieldSheet({
    required this.category,
    required this.currentTeam,
    required this.currentWorkerId,
    required this.workerService,
  });

  final IssueCategory category;
  final MaintenanceTeam? currentTeam;
  final String currentWorkerId;
  final FieldWorkerService workerService;

  @override
  State<_AssignFieldSheet> createState() => _AssignFieldSheetState();
}

class _AssignFieldSheetState extends State<_AssignFieldSheet> {
  late final List<MaintenanceTeam> _teams = MaintenanceTeam.forCategory(
    widget.category,
  );
  late MaintenanceTeam _team = widget.currentTeam ?? _teams.first;
  late final _worker = TextEditingController(text: widget.currentWorkerId);
  final _note = TextEditingController();
  String? _lookupError;
  bool _submitting = false;

  @override
  void dispose() {
    _worker.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _workerId => FieldWorker.normalizeId(_worker.text);

  String? get _workerError =>
      _lookupError ??
      (_worker.text.trim().isEmpty ? null : FieldWorker.idError(_worker.text));

  bool get _noteTooLong => _note.text.trim().length > kMaxProgressNoteLength;

  bool get _canSubmit =>
      !_submitting && _workerId.isNotEmpty && !_noteTooLong;

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final localError = FieldWorker.idError(_worker.text);
    if (localError != null) {
      setState(() => _lookupError = localError);
      return;
    }
    setState(() {
      _submitting = true;
      _lookupError = null;
    });
    try {
      final worker = await widget.workerService.findActiveByWorkerId(_workerId);
      if (!mounted) return;
      if (worker == null) {
        setState(() {
          _submitting = false;
          _lookupError = 'No active worker account found for this ID.';
        });
        return;
      }
      Navigator.of(context).pop((
        team: _team,
        workerId: worker.workerId,
        note: _note.text.trim(),
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _lookupError = 'Could not check the worker ID. Try again.';
      });
    }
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
              'Assign field worker',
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
              'The citizen sees who owns the work and receives an update.',
              style: TextStyle(fontSize: 13.5, height: 1.4, color: tokens.muted),
            ),
            const SizedBox(height: 16),
            Text(
              'MAINTENANCE TEAM',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final team in _teams)
                  ChoiceChip(
                    key: Key('assign-team-${team.key}'),
                    label: Text(team.label),
                    selected: _team.key == team.key,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _team = team);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('assign-staff-field'),
              controller: _worker,
              maxLength: FieldWorker.idLength,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _lookupError = null),
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Worker ID (required)',
                helperText:
                    'Enter the 6-digit worker ID from the worker account. '
                    'Example: 102345',
                errorText: _workerError,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('assign-note-field'),
              controller: _note,
              maxLength: kMaxProgressNoteLength,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'First public notice (optional)',
                helperText: 'Visible to the citizen in Feed and Timeline.',
                errorText: _noteTooLong
                    ? 'Keep the notice under $kMaxProgressNoteLength characters.'
                    : null,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('assign-confirm-btn'),
                onPressed: _canSubmit ? _submit : null,
                child: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Assign report'),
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

/// Unified Public Notices and staff-only Internal Notes card (replaces the
/// duplicate Official Comments feature).
class WardCaseUpdatesCard extends StatefulWidget {
  const WardCaseUpdatesCard({
    super.key,
    required this.report,
    required this.viewModel,
    required this.service,
    this.focusComposer = false,
  });

  final SubmittedReport report;
  final WardTriageViewModel viewModel;
  final WardTriageService service;

  /// Requests focus on the composer when opened from the "Post Notice" shortcut.
  final bool focusComposer;

  @override
  State<WardCaseUpdatesCard> createState() => _WardCaseUpdatesCardState();
}

class _WardCaseUpdatesCardState extends State<WardCaseUpdatesCard> {
  final _composer = TextEditingController();
  final _focusNode = FocusNode();
  bool _internalTab = false;
  bool _posting = false;
  List<ReportProgressNote> _internalNotes = const [];
  bool _loadingInternal = true;

  @override
  void initState() {
    super.initState();
    _loadInternalNotes();
    if (widget.focusComposer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(covariant WardCaseUpdatesCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.focusComposer && widget.focusComposer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _composer.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadInternalNotes() async {
    try {
      final notes = await widget.service.loadInternalNotes(widget.report.id);
      if (!mounted) return;
      setState(() {
        _internalNotes = notes;
        _loadingInternal = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingInternal = false);
    }
  }

  String get _text => _composer.text.trim();

  bool get _canPost =>
      !_posting &&
      _text.length >= kMinProgressNoteLength &&
      _text.length <= kMaxProgressNoteLength;

  Future<void> _post() async {
    if (!_canPost) return;
    setState(() => _posting = true);
    HapticFeedback.selectionClick();
    final body = _text;
    final ok = _internalTab
        ? await widget.viewModel.postInternalNote(widget.report.id, body)
        : await widget.viewModel.postProgressNote(widget.report.id, body);
    if (!mounted) return;

    if (ok) _composer.clear();
    if (ok && _internalTab) await _loadInternalNotes();
    if (!mounted) return;
    setState(() => _posting = false);
    if (!ok) return;

    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          _internalTab
              ? 'Internal note saved. Only ward staff see it.'
              : 'Public notice published to Feed and Timeline.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final notes = _internalTab ? _internalNotes : widget.report.progressNotes;

    return Container(
      key: const Key('case-updates-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CupertinoSlidingSegmentedControl<bool>(
            groupValue: _internalTab,
            backgroundColor: isDark
                ? const Color(0xFF2C2C2E)
                : const Color(0xFFE9E9EE),
            thumbColor: isDark ? const Color(0xFF3A3A3C) : Colors.white,
            onValueChanged: (value) {
              if (value == null) return;
              HapticFeedback.selectionClick();
              setState(() => _internalTab = value);
            },
            children: {
              false: Padding(
                key: const Key('case-updates-tab-public'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Text(
                  'Public notices',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: !_internalTab ? tokens.heading : tokens.muted,
                  ),
                ),
              ),
              true: Padding(
                key: const Key('case-updates-tab-internal'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                child: Text(
                  'Internal notes',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _internalTab ? tokens.heading : tokens.muted,
                  ),
                ),
              ),
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                _internalTab ? Icons.lock_outline_rounded : Icons.campaign_rounded,
                size: 14,
                color: _internalTab ? tokens.muted : tokens.skyText,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _internalTab
                      ? 'Private to ward staff. Citizens never see these notes.'
                      : 'Highlighted inside the Feed comments and Report Timeline.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: tokens.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Composer sits above the list so officers don't scroll past old
          // notices just to publish a new one.
          TextField(
            key: const Key('case-note-field'),
            controller: _composer,
            focusNode: _focusNode,
            maxLength: kMaxProgressNoteLength,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: tokens.ink,
            ),
            decoration: InputDecoration(
              labelText: _internalTab
                  ? 'Internal staff note'
                  : 'Public notice for citizens',
              hintText: _internalTab
                  ? 'Add a handover or inspection note…'
                  : 'e.g. Ward team inspected the site and scheduled repair.',
              helperText:
                  'Min $kMinProgressNoteLength characters · '
                  '${_internalTab ? 'Staff only' : 'Citizen notified'}',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              key: const Key('case-note-post'),
              onPressed: _canPost ? _post : null,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _posting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _internalTab ? Icons.lock_rounded : Icons.send_rounded,
                      size: 18,
                    ),
              label: Text(
                _internalTab ? 'Save internal note' : 'Publish public notice',
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: tokens.hairline.withValues(alpha: 0.6)),
          const SizedBox(height: 14),
          if (_internalTab && _loadingInternal)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (notes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                _internalTab
                    ? 'No internal notes yet.'
                    : 'No public notices yet.',
                key: Key(
                  _internalTab
                      ? 'case-internal-notes-empty'
                      : 'case-public-notes-empty',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                ),
              ),
            )
          else
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _internalTab
                    ? _InternalNoteTile(note: note)
                    : NsOfficialNoticeCard(
                        key: Key('case-note-${note.id}'),
                        note: note,
                      ),
              ),
        ],
      ),
    );
  }
}

class _InternalNoteTile extends StatelessWidget {
  const _InternalNoteTile({required this.note});

  final ReportProgressNote note;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      key: Key('case-note-${note.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.hairline.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.lock_rounded, size: 13, color: tokens.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  note.hasAuthor ? note.author : 'Ward staff',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
              Text(
                _formatNoteDate(context, note.createdAt),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            note.body,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: tokens.ink,
            ),
          ),
        ],
      ),
    );
  }

  static String _formatNoteDate(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatMediumDate(local);
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$date · $time';
  }
}
