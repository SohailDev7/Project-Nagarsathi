import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../repo/moderation_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_shimmer.dart';

/// Moderation history with action, admin and date filters.
///
/// A restore decision can be undone from here: the report goes back on a
/// 7-day hold.
class ModerationHistoryScreen extends StatefulWidget {
  const ModerationHistoryScreen({super.key, this.moderationService});

  final ModerationService? moderationService;

  @override
  State<ModerationHistoryScreen> createState() =>
      _ModerationHistoryScreenState();
}

class _ModerationHistoryScreenState extends State<ModerationHistoryScreen> {
  late final ModerationService _moderation =
      widget.moderationService ?? ModerationService.instance;

  final TextEditingController _adminSearch = TextEditingController();

  List<ModerationLogEntry> _entries = const [];
  bool _loading = true;
  String? _error;
  String _actionFilter = 'all';
  int _daysFilter = 0; // 0 all, 7, 30
  String _adminQuery = '';
  String? _undoBusyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _adminSearch.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _entries.isEmpty;
      _error = null;
    });
    try {
      final entries = await _moderation.history();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
      });
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load the moderation history.';
      });
    }
  }

  Future<void> _undoRestore(ModerationLogEntry entry) async {
    if (_undoBusyId != null) return;
    final reportId = entry.reportId;
    if (reportId.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Put ${entry.trackingCode.isEmpty ? reportId : entry.trackingCode} back on hold?',
        ),
        content: const Text(
          'The report hides again for 7 days and is deleted after that. The '
          'author gets a notice. This is saved in the moderation log.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-undo-restore'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Undo restore'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _undoBusyId = entry.id);
    try {
      await _moderation.undoRestore(reportId: reportId);
      if (!mounted) return;
      setState(() => _undoBusyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Restore undone. The report is on hold.')),
      );
      await _load();
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _undoBusyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _undoBusyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not undo the restore. Try again.')),
      );
    }
  }

  String _actionLabel(ModerationLogEntry entry) {
    switch (entry.action) {
      case 'merge_duplicate':
        return 'Merged duplicate';
      case 'flag_report':
        return 'Flagged (7-day hold)';
      case 'dispute_flag':
        return 'Author disputed';
      case 'resolve_dispute':
        return entry.decision == 'restore'
            ? 'Dispute accepted · restored'
            : 'Dispute reviewed · upheld';
      case 'auto_delete_report':
        return 'Auto-deleted after hold';
      case 'undo_restore':
        return 'Restore undone';
      case 'hold_reminder':
        return 'Reminder sent';
      default:
        return entry.action.replaceAll('_', ' ');
    }
  }

  String _actionKey(ModerationLogEntry entry) {
    switch (entry.action) {
      case 'merge_duplicate':
        return 'merge';
      case 'flag_report':
        return 'flag';
      case 'dispute_flag':
        return 'dispute';
      case 'resolve_dispute':
        return 'decision';
      case 'auto_delete_report':
        return 'delete';
      default:
        return entry.action;
    }
  }

  List<ModerationLogEntry> _filtered() {
    final admin = _adminQuery.trim().toLowerCase();
    final cutoff = _daysFilter == 0
        ? null
        : DateTime.now().subtract(Duration(days: _daysFilter));
    return [
      for (final entry in _entries)
        if ((_actionFilter == 'all' || _actionKey(entry) == _actionFilter) &&
            (admin.isEmpty ||
                entry.adminEmail.toLowerCase().contains(admin) ||
                entry.trackingCode.toLowerCase().contains(admin) ||
                entry.reportId.toLowerCase().contains(admin)) &&
            (cutoff == null ||
                (entry.createdAt != null && entry.createdAt!.isAfter(cutoff))))
          entry,
    ];
  }

  String _when(DateTime? value) {
    if (value == null) return '';
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final visible = _filtered();

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
                child: Row(
                  children: [
                    NsBackButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Moderation history',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            _loading
                                ? 'Loading history…'
                                : '${_entries.length} entries',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: TextField(
                  key: const Key('history-admin-search'),
                  controller: _adminSearch,
                  onChanged: (value) => setState(() => _adminQuery = value),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Search admin email or tracking code',
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('all', 'All'),
                        ('flag', 'Flags'),
                        ('dispute', 'Disputes'),
                        ('decision', 'Decisions'),
                        ('merge', 'Merges'),
                        ('delete', 'Deletes'),
                      ]) ...[
                        ChoiceChip(
                          key: Key('history-action-${entry.$1}'),
                          label: Text(entry.$2),
                          selected: _actionFilter == entry.$1,
                          onSelected: (_) =>
                              setState(() => _actionFilter = entry.$1),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in const [
                        (0, 'All time'),
                        (7, 'Last 7 days'),
                        (30, 'Last 30 days'),
                      ]) ...[
                        ChoiceChip(
                          key: Key('history-days-${entry.$1}'),
                          label: Text(entry.$2),
                          selected: _daysFilter == entry.$1,
                          onSelected: (_) =>
                              setState(() => _daysFilter = entry.$1),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                        children: [
                          if (_loading)
                            const NsShimmer(
                              key: Key('history-loading'),
                              child: NsSkeletonListCard(rows: 5),
                            )
                          else if (_error != null)
                            Text(
                              _error!,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            )
                          else if (visible.isEmpty)
                            Text(
                              'No history entries match these filters.',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            )
                          else
                            for (final entry in visible)
                              _buildEntry(entry, tokens),
                        ],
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

  Widget _buildEntry(ModerationLogEntry entry, NsColors tokens) {
    final busy = _undoBusyId == entry.id;
    final code = entry.trackingCode.isEmpty
        ? entry.reportId
        : entry.trackingCode;
    final details = <String>[
      if (entry.reason.isNotEmpty) entry.reason.replaceAll('_', ' '),
      if (entry.note.isNotEmpty) entry.note,
    ].join(' · ');
    return Container(
      key: Key('history-entry-${entry.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _actionLabel(entry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
              if (code.isNotEmpty)
                NsChip(label: code, compact: true, tone: NsChipTone.sky),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            [
              if (entry.adminEmail.isNotEmpty) entry.adminEmail,
              if (entry.createdAt != null) _when(entry.createdAt),
            ].join(' · '),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              details,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: tokens.ink,
              ),
            ),
          ],
          if (entry.isRestoreDecision && entry.reportId.isNotEmpty) ...[
            const SizedBox(height: 2),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: Key('undo-restore-${entry.reportId}'),
                onPressed: busy ? null : () => _undoRestore(entry),
                icon: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.undo_rounded, size: 18),
                label: const Text('Undo restore'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
