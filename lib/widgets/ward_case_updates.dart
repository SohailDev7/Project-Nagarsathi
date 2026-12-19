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
import 'ns_card.dart';

/// Who the ward handed the report to, and the way to change it (US-32).
class WardFieldAssignmentCard extends StatelessWidget {
  const WardFieldAssignmentCard({
    super.key,
    required this.report,
    required this.onAssign,
  });

  final SubmittedReport report;
  final VoidCallback onAssign;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final team = MaintenanceTeam.tryFromKey(report.assignedTeam);
    final workerId = report.assignedWorkerId?.trim() ?? '';
    final staff = report.assignedStaff?.trim() ?? '';

    return NsCard(
      key: const Key('case-assignment-card'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      radius: 18,
      depth: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.engineering_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  report.hasFieldAssignment
                      ? 'Handed to the field'
                      : 'Not assigned yet',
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
          const SizedBox(height: 8),
          if (report.hasFieldAssignment) ...[
            if (team != null)
              _AssignmentRow(
                icon: Icons.groups_rounded,
                text: team.label,
                key: const Key('case-assignment-team'),
              ),
            if (workerId.isNotEmpty) ...[
              const SizedBox(height: 6),
              _AssignmentRow(
                icon: Icons.badge_rounded,
                text: 'Worker ID: $workerId',
                key: const Key('case-assignment-worker-id'),
              ),
            ],
            if (staff.isNotEmpty) ...[
              const SizedBox(height: 6),
              _AssignmentRow(
                icon: Icons.person_pin_rounded,
                text: staff,
                key: const Key('case-assignment-staff'),
              ),
            ],
            if (report.assignedAt != null) ...[
              const SizedBox(height: 6),
              _AssignmentRow(
                icon: Icons.schedule_rounded,
                text: 'Assigned ${_formatDate(context, report.assignedAt!)}',
              ),
            ],
          ] else
            Text(
              'Pick a maintenance team and enter a worker ID so the work has an '
              'owner.',
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('case-assign-btn'),
            onPressed: onAssign,
            icon: const Icon(Icons.assignment_ind_rounded, size: 18),
            label: Text(
              report.hasFieldAssignment ? 'Change assignment' : 'Assign',
            ),
          ),
        ],
      ),
    );
  }

  static String _formatDate(BuildContext context, DateTime value) =>
      MaterialLocalizations.of(
        context,
      ).formatMediumDate(value.toLocal());
}

class _AssignmentRow extends StatelessWidget {
  const _AssignmentRow({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: tokens.muted),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: tokens.ink,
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
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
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
      final worker = await widget.workerService.findActiveByWorkerId(
        _workerId,
      );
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
      padding: EdgeInsets.fromLTRB(22, 4, 22, 20 + insets.bottom),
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
              'The citizen sees who owns the work and hears about the change.',
              style: TextStyle(fontSize: 13, height: 1.35, color: tokens.muted),
            ),
            const SizedBox(height: 14),
            Text(
              'MAINTENANCE TEAM',
              style: TextStyle(
                fontSize: 10.5,
                letterSpacing: 0.7,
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
            const SizedBox(height: 14),
            TextField(
              key: const Key('assign-staff-field'),
              controller: _worker,
              maxLength: FieldWorker.idLength,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _lookupError = null),
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
              ],
              decoration: InputDecoration(
                labelText: 'Worker ID (required)',
                helperText:
                    'Enter the 6-digit worker ID from the worker account. '
                    'Example: 102345',
                errorText: _workerError,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('assign-note-field'),
              controller: _note,
              maxLength: kMaxProgressNoteLength,
              minLines: 2,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'First public note (optional)',
                helperText: 'The citizen reads this.',
                errorText: _noteTooLong
                    ? 'Keep the note under $kMaxProgressNoteLength characters.'
                    : null,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('assign-confirm-btn'),
              onPressed: _canSubmit ? _submit : null,
              child: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Assign report'),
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

/// Public progress notes and the staff-only internal notes tab (US-32).
class WardCaseUpdatesCard extends StatefulWidget {
  const WardCaseUpdatesCard({
    super.key,
    required this.report,
    required this.viewModel,
    required this.service,
  });

  final SubmittedReport report;
  final WardTriageViewModel viewModel;
  final WardTriageService service;

  @override
  State<WardCaseUpdatesCard> createState() => _WardCaseUpdatesCardState();
}

class _WardCaseUpdatesCardState extends State<WardCaseUpdatesCard> {
  final _composer = TextEditingController();
  bool _internalTab = false;
  bool _posting = false;
  List<ReportProgressNote> _internalNotes = const [];
  bool _loadingInternal = true;

  @override
  void initState() {
    super.initState();
    _loadInternalNotes();
  }

  @override
  void dispose() {
    _composer.dispose();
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
              : 'Update posted. The citizen was told.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final notes = _internalTab
        ? _internalNotes
        : widget.report.progressNotes;

    return NsCard(
      key: const Key('case-updates-card'),
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      radius: 18,
      depth: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  key: const Key('case-updates-tab-public'),
                  label: const Text('Public updates'),
                  selected: !_internalTab,
                  onSelected: (_) => setState(() => _internalTab = false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  key: const Key('case-updates-tab-internal'),
                  label: const Text('Internal notes'),
                  selected: _internalTab,
                  onSelected: (_) => setState(() => _internalTab = true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _internalTab
                ? 'Only ward staff see these notes. The citizen is never told.'
                : 'The citizen and every supporter can read these notes.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 12),
          if (_internalTab && _loadingInternal)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else if (notes.isEmpty)
            Text(
              _internalTab
                  ? 'No internal notes yet.'
                  : 'No public updates yet.',
              key: Key(
                _internalTab
                    ? 'case-internal-notes-empty'
                    : 'case-public-notes-empty',
              ),
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            )
          else
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _NoteTile(note: note, internal: _internalTab),
              ),
          const SizedBox(height: 4),
          TextField(
            key: const Key('case-note-field'),
            controller: _composer,
            maxLength: kMaxProgressNoteLength,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: _internalTab
                  ? 'Internal note'
                  : 'Public progress note',
              helperText:
                  'At least $kMinProgressNoteLength characters. '
                  '${_internalTab ? 'Staff only.' : 'The citizen reads it.'}',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const Key('case-note-post'),
            onPressed: _canPost ? _post : null,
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
            label: Text(_internalTab ? 'Save internal note' : 'Post update'),
          ),
        ],
      ),
    );
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.note, required this.internal});

  final ReportProgressNote note;
  final bool internal;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      key: Key('case-note-${note.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                internal ? Icons.lock_rounded : Icons.campaign_rounded,
                size: 13,
                color: tokens.accentText,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  note.hasAuthor ? note.author : 'Ward office',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
              ),
              Text(
                _formatNoteDate(context, note.createdAt),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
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
