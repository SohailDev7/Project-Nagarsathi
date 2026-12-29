import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/report_progress.dart';
import '../repo/ward_triage_service.dart';
import '../viewmodel/ward_triage_view_model.dart';
import 'ns_ward_notice_card.dart';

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
