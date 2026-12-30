import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/municipality.dart';
import '../viewmodel/municipality_home_view_model.dart';
import '../widgets/municipality_report_card.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_text_field.dart';
import 'report_timeline_screen.dart';

/// Read-only report details for the municipality dashboard, with the
/// municipality actions on an escalated report: add a note for the ward, move
/// the report to another ward, or close it with a reason.
class MunicipalityCaseDetailScreen extends StatefulWidget {
  const MunicipalityCaseDetailScreen({
    super.key,
    required this.report,
    required this.viewModel,
  });

  final SubmittedReport report;
  final MunicipalityHomeViewModel viewModel;

  @override
  State<MunicipalityCaseDetailScreen> createState() =>
      _MunicipalityCaseDetailScreenState();
}

class _MunicipalityCaseDetailScreenState
    extends State<MunicipalityCaseDetailScreen> {
  late Future<String?> _officerName;

  @override
  void initState() {
    super.initState();
    _officerName = _loadOfficerName(widget.report);
  }

  /// Best-effort lookup of the ward officer's name. Rules may hide the
  /// roster, in which case the screen still shows the ward.
  Future<String?> _loadOfficerName(SubmittedReport report) async {
    final ward = report.ward;
    if (ward == null) return null;
    final municipality = Municipality.fromValue(report.municipality);
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('ward_officers')
          .get()
          .timeout(const Duration(seconds: 6));
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final assigned = data['assignedWard'];
        final wardValue = assigned is num
            ? assigned.toInt()
            : int.tryParse('$assigned');
        if (wardValue != ward) continue;
        if (Municipality.fromValue(
              data['municipality'] ?? data['municipalityName'],
            ) !=
            municipality) {
          continue;
        }
        if (data['status'] != 'active') continue;
        final name = data['fullName'] ?? data['name'];
        if (name is String && name.trim().isNotEmpty) return name.trim();
      }
    } catch (_) {
      // Roster read is optional.
    }
    return null;
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _addNote(SubmittedReport report, AppStrings strings) async {
    final vm = widget.viewModel;
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _TextActionSheet(
        title: strings.muniAddNote,
        hint: strings.muniAddNoteHint,
        confirmLabel: strings.muniSendNote,
        strings: strings,
      ),
    );
    if (note == null || !mounted) return;
    final ok = await vm.addNote(report.id, note);
    _toast(
      ok
          ? strings.muniNoteSent
          : (vm.actionError ?? strings.muniActionFailed),
    );
  }

  Future<void> _closeReport(SubmittedReport report, AppStrings strings) async {
    final vm = widget.viewModel;
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _TextActionSheet(
        title: strings.muniCloseReport,
        hint: strings.muniCloseReportHint,
        confirmLabel: strings.muniCloseReport,
        strings: strings,
      ),
    );
    if (reason == null || !mounted) return;
    final ok = await vm.closeEscalated(report.id, reason);
    _toast(
      ok ? strings.muniClosed : (vm.actionError ?? strings.muniActionFailed),
    );
  }

  Future<void> _reassign(SubmittedReport report, AppStrings strings) async {
    final vm = widget.viewModel;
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
        currentWard: report.ward,
        wardCount: municipality.wardCount,
        strings: strings,
      ),
    );
    if (result == null || !mounted) return;
    final ok = await vm.reassign(
      report.id,
      toWard: result.toWard,
      note: result.note,
    );
    _toast(
      ok
          ? strings.muniReassigned
          : (vm.actionError ?? strings.muniActionFailed),
    );
  }

  void _openTimeline(SubmittedReport report, AppStrings strings) {
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => ReportTimelineScreen(
          reportId: report.id,
          initialTitle: report.category.label(strings),
          initialWard: report.ward == null
              ? null
              : strings.muniWardLabel(report.ward!),
          initialTrackingCode: report.trackingCode,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final vm = widget.viewModel;

    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final report = vm.reportById(widget.report.id) ?? widget.report;
        final now = DateTime.now();
        final overdue = municipalityIsOverdueAt(report, now);
        final age = municipalityAgeLabel(municipalityWaitingSince(report), now);
        final busy = vm.isBusy(report.id);
        final hasResolution =
            (report.resolutionNote ?? '').trim().isNotEmpty ||
            report.resolutionPhotos.isNotEmpty ||
            report.resolvedAt != null;
        final hasReopen =
            report.hasDisputeHistory ||
            (report.reopenExplanation ?? '').trim().isNotEmpty ||
            report.reopenPhotos.isNotEmpty;
        final hasEscalation =
            (report.escalationReason ?? '').trim().isNotEmpty ||
            (report.escalationNote ?? '').trim().isNotEmpty ||
            report.escalatedAt != null;
        final hasReply =
            (report.officerResponse ?? '').trim().isNotEmpty ||
            report.officerResponsePhotos.isNotEmpty;

        return Scaffold(
          body: NsBackground(
            staff: true,
            ambientGlow: true,
            child: SafeArea(
              bottom: false,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            NsBackButton(
                              key: const Key('muni-detail-back'),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    strings.muniCaseTitle,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.muted,
                                    ),
                                  ),
                                  Text(
                                    report.category.label(strings),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 24,
                                      height: 1.15,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.heading,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            NsChip(
                              label: municipalityStatusLabel(report, strings),
                              tone: municipalityStatusTone(report.status),
                              compact: true,
                            ),
                            NsChip(
                              label: report.priority.label,
                              tone: report.priority.rank >=
                                      ReportPriority.high.rank
                                  ? NsChipTone.sun
                                  : NsChipTone.sky,
                              compact: true,
                            ),
                            NsChip(
                              label: municipalitySlaLabel(report, now, strings),
                              tone: municipalitySlaTone(report, now),
                              compact: true,
                            ),
                            NsChip(
                              label: strings.muniWaitingFor(age),
                              tone: overdue
                                  ? NsChipTone.sun
                                  : NsChipTone.muted,
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '${strings.muniWardLabel(report.ward ?? 0)} · '
                          '${report.trackingCode}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _DetailSection(
                          title: strings.muniOriginalIssue,
                          children: [
                            Text(
                              report.description,
                              key: const Key('muni-detail-description'),
                              style: TextStyle(
                                fontSize: 14.5,
                                height: 1.4,
                                fontWeight: FontWeight.w500,
                                color: tokens.ink,
                              ),
                            ),
                            if (report.photoUrls.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              MunicipalityPhotoStrip(
                                urls: report.photoUrls,
                                keyPrefix: 'muni-original-photo',
                              ),
                            ],
                          ],
                        ),
                        if (hasReopen) ...[
                          const SizedBox(height: 12),
                          _DetailSection(
                            title: strings.muniCitizenReopen,
                            children: [
                              if ((report.reopenExplanation ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                _FieldText(
                                  label: strings.muniCitizenNote,
                                  value: report.reopenExplanation!.trim(),
                                  valueKey: const Key('muni-reopen-note'),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (report.hasReopenPhotos) ...[
                                MunicipalityPhotoStrip(
                                  urls: report.reopenPhotos,
                                  keyPrefix: 'muni-reopen-photo',
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (report.reopenedAt != null)
                                _MetaText(
                                  '${strings.muniCitizenReopen} · '
                                  '${_dateText(report.reopenedAt)}',
                                ),
                            ],
                          ),
                        ],
                        if (hasResolution) ...[
                          const SizedBox(height: 12),
                          _DetailSection(
                            title: strings.muniWardResolution,
                            children: [
                              if ((report.resolutionNote ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                _FieldText(
                                  label: strings.muniResolutionNote,
                                  value: report.resolutionNote!.trim(),
                                  valueKey: const Key('muni-resolution-note'),
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (report.resolutionPhotos.isNotEmpty) ...[
                                MunicipalityPhotoStrip(
                                  urls: report.resolutionPhotos,
                                  keyPrefix: 'muni-resolution-photo',
                                ),
                                const SizedBox(height: 8),
                              ],
                              if (report.resolvedAt != null)
                                _MetaText(
                                  '${strings.statusResolved} · '
                                  '${_dateText(report.resolvedAt)}',
                                ),
                            ],
                          ),
                        ],
                        if (hasEscalation) ...[
                          const SizedBox(height: 12),
                          _DetailSection(
                            title: strings.muniEscalation,
                            children: [
                              if ((report.escalationReason ?? '')
                                  .trim()
                                  .isNotEmpty)
                                _FieldText(
                                  label: strings.muniEscalationReason,
                                  value: report.escalationReason!.trim(),
                                ),
                              if ((report.escalationNote ?? '')
                                  .trim()
                                  .isNotEmpty) ...[
                                const SizedBox(height: 8),
                                _FieldText(
                                  label: strings.muniEscalationNote,
                                  value: report.escalationNote!.trim(),
                                  valueKey: const Key('muni-escalation-note'),
                                ),
                              ],
                              if (report.escalatedAt != null) ...[
                                const SizedBox(height: 8),
                                _MetaText(
                                  '${strings.muniEscalation} · '
                                  '${_dateText(report.escalatedAt)}',
                                ),
                              ],
                            ],
                          ),
                        ],
                        if (hasReply) ...[
                          const SizedBox(height: 12),
                          _DetailSection(
                            title: strings.muniOfficerResponse,
                            children: [
                              if ((report.officerResponse ?? '')
                                  .trim()
                                  .isNotEmpty)
                                _FieldText(
                                  label: strings.muniOfficerResponse,
                                  value: report.officerResponse!.trim(),
                                ),
                              if (report.officerResponsePhotos.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                MunicipalityPhotoStrip(
                                  urls: report.officerResponsePhotos,
                                  keyPrefix: 'muni-response-photo',
                                ),
                              ],
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        _DetailSection(
                          title: strings.muniWardOfficer,
                          children: [
                            FutureBuilder<String?>(
                              future: _officerName,
                              builder: (context, snapshot) {
                                final name = snapshot.data;
                                final officer = name == null
                                    ? strings.muniWardLabel(report.ward ?? 0)
                                    : '$name · '
                                          '${strings.muniWardLabel(report.ward ?? 0)}';
                                return Text(
                                  officer,
                                  key: const Key('muni-officer-name'),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.ink,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _DetailSection(
                          title: strings.muniProgressNotes,
                          children: [
                            if (report.progressNotes.isEmpty)
                              Text(
                                strings.muniNoUpdates,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.muted,
                                ),
                              )
                            else
                              for (var i = 0;
                                  i < report.progressNotes.length &&
                                      i < 10;
                                  i++) ...[
                                if (i > 0) const SizedBox(height: 10),
                                Text(
                                  report.progressNotes[i].body,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.35,
                                    fontWeight: FontWeight.w500,
                                    color: tokens.ink,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    [
                                      if (report.progressNotes[i].hasAuthor)
                                        report.progressNotes[i].author,
                                      _dateText(
                                        report.progressNotes[i].createdAt,
                                      ),
                                    ].join(' · '),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ),
                              ],
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            key: const Key('muni-view-timeline'),
                            onPressed: () => _openTimeline(report, strings),
                            icon: const Icon(Icons.timeline_rounded, size: 18),
                            label: Text(strings.muniViewTimeline),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _DetailSection(
                          title: strings.muniQuickActions,
                          children: [
                            if (report.isEscalated) ...[
                              SizedBox(
                                height: 48,
                                child: FilledButton.icon(
                                  key: const Key('muni-add-note-btn'),
                                  onPressed: busy
                                      ? null
                                      : () => _addNote(report, strings),
                                  icon: const Icon(
                                    Icons.sticky_note_2_rounded,
                                    size: 18,
                                  ),
                                  label: Text(strings.muniAddNote),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('muni-reassign-btn'),
                                  onPressed: busy
                                      ? null
                                      : () => _reassign(report, strings),
                                  icon: const Icon(
                                    Icons.swap_horiz_rounded,
                                    size: 18,
                                  ),
                                  label: Text(strings.muniReassign),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('muni-close-btn'),
                                  onPressed: busy
                                      ? null
                                      : () => _closeReport(report, strings),
                                  icon: const Icon(
                                    Icons.task_alt_rounded,
                                    size: 18,
                                  ),
                                  label: Text(strings.muniCloseReport),
                                ),
                              ),
                            ] else
                              SizedBox(
                                height: 48,
                                child: OutlinedButton.icon(
                                  key: const Key('muni-add-note-btn'),
                                  onPressed: busy
                                      ? null
                                      : () => _addNote(report, strings),
                                  icon: const Icon(
                                    Icons.sticky_note_2_rounded,
                                    size: 18,
                                  ),
                                  label: Text(strings.muniAddNote),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static String _dateText(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _DetailSection extends StatelessWidget {
  const _DetailSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return NsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _FieldText extends StatelessWidget {
  const _FieldText({
    required this.label,
    required this.value,
    this.valueKey,
  });

  final String label;
  final String value;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          key: valueKey,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            fontWeight: FontWeight.w500,
            color: tokens.ink,
          ),
        ),
      ],
    );
  }
}

class _MetaText extends StatelessWidget {
  const _MetaText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
    );
  }
}

class _TextActionSheet extends StatefulWidget {
  const _TextActionSheet({
    required this.title,
    required this.hint,
    required this.confirmLabel,
    required this.strings,
  });

  final String title;
  final String hint;
  final String confirmLabel;
  final AppStrings strings;

  @override
  State<_TextActionSheet> createState() => _TextActionSheetState();
}

class _TextActionSheetState extends State<_TextActionSheet> {
  final TextEditingController _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.length < 5) {
      setState(() => _error = widget.strings.muniNoteTooShort);
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 14),
            NsTextField(
              key: const Key('muni-sheet-text'),
              controller: _controller,
              label: widget.hint,
              hint: widget.hint,
              maxLength: 500,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('muni-sheet-submit'),
                onPressed: _submit,
                child: Text(widget.confirmLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReassignWardSheet extends StatefulWidget {
  const _ReassignWardSheet({
    required this.currentWard,
    required this.wardCount,
    required this.strings,
  });

  final int? currentWard;
  final int wardCount;
  final AppStrings strings;

  @override
  State<_ReassignWardSheet> createState() => _ReassignWardSheetState();
}

class _ReassignWardSheetState extends State<_ReassignWardSheet> {
  final TextEditingController _noteController = TextEditingController();
  int? _selectedWard;
  String? _error;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _submit() {
    final ward = _selectedWard;
    if (ward == null) {
      setState(() => _error = widget.strings.muniReassignHint);
      return;
    }
    final note = _noteController.text.trim();
    if (note.length < 5) {
      setState(() => _error = widget.strings.muniNoteTooShort);
      return;
    }
    Navigator.of(context).pop((toWard: ward, note: note));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final wards = [
      for (var ward = 1; ward <= widget.wardCount; ward++)
        if (ward != widget.currentWard) ward,
    ];
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.strings.muniReassign,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.strings.muniReassignHint,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final ward in wards)
                  ChoiceChip(
                    key: Key('muni-reassign-ward-$ward'),
                    label: Text(widget.strings.muniWardLabel(ward)),
                    selected: _selectedWard == ward,
                    onSelected: (_) => setState(() {
                      _selectedWard = ward;
                      _error = null;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            NsTextField(
              key: const Key('muni-reassign-note'),
              controller: _noteController,
              label: widget.strings.muniReassignNoteHint,
              hint: widget.strings.muniReassignNoteHint,
              maxLength: 500,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton(
                key: const Key('muni-reassign-submit'),
                onPressed: _submit,
                child: Text(widget.strings.muniReassignConfirm),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
