import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/moderation_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_shimmer.dart';
import 'duplicate_scan_screen.dart';
import 'moderation_history_screen.dart';

/// Super admin moderation tool.
///
/// Opens on the review queue with three tabs: disputes, reports on a 7-day hold
/// and all reports. An admin can flag a report (7-day hold, then auto-delete),
/// review disputes with a preset reason, merge many duplicates into one master
/// in a single action, and select many reports to flag or merge in bulk.
class ReportModerationScreen extends StatefulWidget {
  const ReportModerationScreen({
    super.key,
    this.moderationService,
    this.reportService,
  });

  /// Injectable for tests and previews.
  final ModerationService? moderationService;
  final ReportService? reportService;

  @override
  State<ReportModerationScreen> createState() => _ReportModerationScreenState();
}

class _ReportModerationScreenState extends State<ReportModerationScreen> {
  late final ModerationService _moderation =
      widget.moderationService ?? ModerationService.instance;
  late final ReportService _reportsService =
      widget.reportService ?? ReportService.instance;

  final TextEditingController _searchController = TextEditingController();

  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;
  int _tab = 0; // 0 all reports, 1 disputes, 2 on hold
  String _search = '';
  String? _reasonFilter;
  int? _wardFilter;
  bool _selecting = false;
  final Set<String> _selected = <String>{};
  final Map<String, int> _aiScores = <String, int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _reports.isEmpty;
      _error = null;
    });
    try {
      final reports = await _reportsService.moderationReports(limit: 200);
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _loading = false;
        _selected.removeWhere(
          (id) => !reports.any((report) => report.id == id),
        );
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load reports.';
      });
    }
  }

  String _codeFor(String reportId, String trackingCode) =>
      trackingCode.trim().isEmpty ? reportId : trackingCode.trim();

  String _day(DateTime value) {
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year}';
  }

  String _reasonLabel(String? reason) => switch (reason) {
    'false' => 'a false report',
    'abusive' => 'abusive content',
    _ => 'spam',
  };

  String _disputeReasonLabel(String? reason) => switch (reason) {
    'not_spam' => 'this is not spam',
    'wrong_photo' => 'the photo does not match',
    'already_fixed' => 'the issue is already fixed',
    'other' => 'another reason',
    _ => 'no reason given',
  };

  // ─── Lists, search and filters ────────────────────────────────────────────

  bool _matchesSearch(SubmittedReport report, String query) {
    if (query.isEmpty) return true;
    final haystack = [
      report.trackingCode,
      report.description,
      report.category.labelFor(language: 'en'),
      report.authorName ?? '',
      report.reporterId ?? '',
    ].join(' ').toLowerCase();
    return haystack.contains(query);
  }

  bool _matchesReason(SubmittedReport report) {
    final filter = _reasonFilter;
    if (filter == null) return true;
    return report.moderationReason == filter;
  }

  bool _matchesWard(SubmittedReport report) {
    final ward = _wardFilter;
    if (ward == null) return true;
    return report.ward == ward;
  }

  List<int> _wardsInReports() {
    final wards = <int>{
      for (final report in _reports)
        if (report.ward != null) report.ward!,
    }.toList()..sort();
    return wards;
  }

  List<SubmittedReport> _reportsForTab() {
    final query = _search.trim().toLowerCase();
    Iterable<SubmittedReport> source;
    if (_tab == 1) {
      source = _reports.where((r) => r.isDisputePending && !r.isMerged);
    } else if (_tab == 2) {
      source = _reports.where(
        (r) => r.isFlaggedSpam && !r.isMerged && !r.isDisputePending,
      );
    } else {
      source = _reports;
    }
    return [
      for (final report in source)
        if (_matchesSearch(report, query) &&
            _matchesReason(report) &&
            _matchesWard(report))
          report,
    ];
  }

  // ─── Flag (7-day hold) ────────────────────────────────────────────────────

  Future<void> _flag(SubmittedReport report) async {
    if (_busyId != null) return;
    final choice = await showModalBottomSheet<_FlagChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _FlagSheet(reportCode: report.trackingCode),
    );
    if (choice == null || !mounted) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await _moderation.flag(
        reportId: report.id,
        reason: choice.reason,
        note: choice.note,
        trackingCode: report.trackingCode,
      );
      if (!mounted) return;
      setState(() => _busyId = null);
      final label = _reasonLabel(choice.reason);
      final holdUntil = result.holdUntil;
      final deleteNote = holdUntil == null
          ? ''
          : ' It will be deleted on ${_day(holdUntil)}.';
      final emailNote = switch (result.emailStatus) {
        'sent' => ' and by email.',
        'failed' => ' (email failed).',
        _ => ' (no email on file).',
      };
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${report.trackingCode} flagged as $label and hidden for '
            '${result.holdDays} days.$deleteNote Warning sent in the app'
            '$emailNote',
          ),
        ),
      );
      await _load();
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not flag the report. Try again.')),
      );
    }
  }

  Future<void> _flagMany() async {
    final targets = _reports.where((r) => _selected.contains(r.id)).toList();
    if (targets.isEmpty || _busyId != null) return;
    final choice = await showModalBottomSheet<_FlagChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _FlagSheet(
        reportCode: '${targets.length} reports',
        count: targets.length,
      ),
    );
    if (choice == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = 'bulk');
    var flagged = 0;
    var skipped = 0;
    try {
      for (final report in targets) {
        try {
          await _moderation.flag(
            reportId: report.id,
            reason: choice.reason,
            note: choice.note,
            trackingCode: report.trackingCode,
          );
          flagged += 1;
        } on ModerationException {
          skipped += 1;
        } catch (_) {
          skipped += 1;
        }
      }
      if (!mounted) return;
      setState(() {
        _busyId = null;
        _selected.clear();
        _selecting = false;
      });
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            skipped == 0
                ? 'Flagged $flagged reports for 7 days.'
                : 'Flagged $flagged reports. $skipped could not be flagged.',
          ),
        ),
      );
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not flag the reports. Try again.')),
      );
    }
  }

  // ─── Dispute decision ─────────────────────────────────────────────────────

  Future<void> _resolve(SubmittedReport report, String decision) async {
    if (_busyId != null) return;
    final choice = await showModalBottomSheet<_DecisionChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) =>
          _DecisionSheet(reportCode: report.trackingCode, decision: decision),
    );
    if (choice == null || !mounted) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _moderation.resolveDispute(
        reportId: report.id,
        decision: decision,
        reason: choice.reason,
        note: choice.note,
      );
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            decision == 'restore'
                ? '${report.trackingCode} restored to public view.'
                : 'Flag upheld for ${report.trackingCode}.',
          ),
        ),
      );
      await _load();
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save the decision. Try again.'),
        ),
      );
    }
  }

  // ─── AI duplicate check ───────────────────────────────────────────────────

  Future<void> _findDuplicates(SubmittedReport report) async {
    if (_busyId != null) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final matches = await _moderation.findDuplicates(report.id);
      if (!mounted) return;
      setState(() {
        _busyId = null;
        if (matches.isNotEmpty) {
          _aiScores[report.id] = matches
              .map((match) => match.confidencePercent)
              .reduce((a, b) => a > b ? a : b);
        }
      });
      if (matches.isEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'No likely duplicates found for ${report.trackingCode}.',
            ),
          ),
        );
        return;
      }
      await _showDuplicateSheet(report, matches);
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not check duplicates. Try again.')),
      );
    }
  }

  Future<void> _showDuplicateSheet(
    SubmittedReport report,
    List<DuplicateMatch> matches,
  ) async {
    final tokens = NsColors.of(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.78;

    final choice = await showModalBottomSheet<_MergeChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Possible duplicates for ${report.trackingCode}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'AI suggestions. Choose which report should stay as the master.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final match in matches)
                        _buildMatchCard(sheetContext, report, match),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;
    await _merge(
      primaryId: choice.primaryId,
      primaryCode: choice.primaryCode,
      duplicateId: choice.duplicateId,
      duplicateCode: choice.duplicateCode,
    );
  }

  Widget _buildMatchCard(
    BuildContext sheetContext,
    SubmittedReport report,
    DuplicateMatch match,
  ) {
    final tokens = NsColors.of(sheetContext);
    final matchCode = _codeFor(match.reportId, match.trackingCode);
    final place = match.ward == null ? null : 'Ward ${match.ward}';
    final meta = [
      if (match.category.isNotEmpty) match.category,
      ?place,
      '${match.upvoteCount} upvotes',
    ].join(' · ');

    return Container(
      key: Key('duplicate-suggestion-${match.reportId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              NsChip(label: matchCode, compact: true, tone: NsChipTone.sky),
              const SizedBox(width: 6),
              NsChip(
                label: '${match.confidencePercent}% match',
                compact: true,
                tone: match.confidencePercent >= 75
                    ? NsChipTone.green
                    : NsChipTone.sun,
              ),
            ],
          ),
          if (match.reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              match.reason,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ],
          if (match.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              match.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            meta,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                key: Key('merge-into-${match.reportId}'),
                onPressed: () => Navigator.of(sheetContext).pop(
                  _MergeChoice(
                    primaryId: report.id,
                    primaryCode: report.trackingCode,
                    duplicateId: match.reportId,
                    duplicateCode: matchCode,
                  ),
                ),
                child: Text('Merge into ${report.trackingCode}'),
              ),
              OutlinedButton(
                key: Key('merge-master-${match.reportId}'),
                onPressed: () => Navigator.of(sheetContext).pop(
                  _MergeChoice(
                    primaryId: match.reportId,
                    primaryCode: matchCode,
                    duplicateId: report.id,
                    duplicateCode: report.trackingCode,
                  ),
                ),
                child: Text('Make $matchCode master'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Merge duplicate into primary master ──────────────────────────────────

  Future<void> _linkDuplicate(SubmittedReport report) async {
    if (_busyId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final rawCode = await showDialog<String>(
      context: context,
      builder: (_) => _LinkDuplicateDialog(reportCode: report.trackingCode),
    );
    if (rawCode == null || !mounted) return;

    final normalized = rawCode.trim().toUpperCase();
    if (normalized.isEmpty) return;
    final matches = _reports
        .where(
          (item) =>
              item.id != report.id &&
              item.trackingCode.toUpperCase() == normalized,
        )
        .toList();
    if (matches.isEmpty) {
      messenger.showSnackBar(
        SnackBar(content: Text('No loaded report matches $normalized.')),
      );
      return;
    }
    final master = matches.first;
    if (master.isMerged) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('That report is already merged into another report.'),
        ),
      );
      return;
    }
    await _merge(
      primaryId: master.id,
      primaryCode: master.trackingCode,
      duplicateId: report.id,
      duplicateCode: report.trackingCode,
    );
  }

  Future<bool> _confirmMerge({
    required String primaryCode,
    required List<String> duplicateCodes,
  }) async {
    final count = duplicateCodes.length;
    final title = count == 1
        ? 'Merge ${duplicateCodes.first} into $primaryCode?'
        : 'Merge $count duplicates into $primaryCode?';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(
          count == 1
              ? 'Upvotes, subscribers and comments move to $primaryCode. '
                    'The duplicate is hidden from public view.'
              : 'Merge ${duplicateCodes.join(', ')} into $primaryCode. '
                    'Upvotes, subscribers and comments move to the master.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-merge-duplicate'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(count == 1 ? 'Merge' : 'Merge all $count'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  String _codeById(String id) {
    for (final report in _reports) {
      if (report.id == id) return _codeFor(report.id, report.trackingCode);
    }
    return id;
  }

  Future<bool> _merge({
    required String primaryId,
    required String primaryCode,
    required String duplicateId,
    required String duplicateCode,
    List<String> otherDuplicates = const [],
  }) async {
    if (_busyId != null) return false;
    final messenger = ScaffoldMessenger.of(context);
    final duplicateIds = [duplicateId, ...otherDuplicates];
    final duplicateCodes = [
      duplicateCode,
      for (final id in otherDuplicates) _codeById(id),
    ];
    if (!await _confirmMerge(
      primaryCode: primaryCode,
      duplicateCodes: duplicateCodes,
    )) {
      return false;
    }
    if (!mounted) return false;
    setState(() => _busyId = primaryId);
    try {
      if (duplicateIds.length == 1) {
        final result = await _moderation.merge(
          primaryReportId: primaryId,
          duplicateReportId: duplicateId,
          primaryTrackingCode: primaryCode,
          duplicateTrackingCode: duplicateCode,
        );
        if (!mounted) return false;
        setState(() => _busyId = null);
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Merged ${result.duplicateTrackingCode} into '
              '${result.primaryTrackingCode}. Total: ${result.upvoteCount} '
              'upvotes, ${result.subscriberCount} subscribers, '
              '${result.commentsMerged} comments moved.',
            ),
          ),
        );
      } else {
        final result = await _moderation.mergeGroup(
          primaryReportId: primaryId,
          duplicateReportIds: duplicateIds,
        );
        if (!mounted) return false;
        setState(() => _busyId = null);
        final failedNote = result.failed.isEmpty
            ? ''
            : ' ${result.failed.length} could not be merged.';
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Merged ${result.mergedCount} reports into '
              '${result.primaryTrackingCode.isEmpty ? primaryCode : result.primaryTrackingCode}. '
              'Total: ${result.upvoteCount} upvotes, '
              '${result.subscriberCount} subscribers, '
              '${result.commentsMerged} comments moved.$failedNote',
            ),
          ),
        );
      }
      await _load();
      return true;
    } on ModerationException catch (error) {
      if (!mounted) return false;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not merge the reports. Try again.'),
        ),
      );
      return false;
    }
  }

  Future<void> _mergeSelected() async {
    final targets = _reports.where((r) => _selected.contains(r.id)).toList();
    if (targets.length < 2 || _busyId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final masterId = await _pickMaster(
      title: 'Merge ${targets.length} selected reports',
      sides: [
        for (final report in targets)
          _MasterOption(
            id: report.id,
            code: _codeFor(report.id, report.trackingCode),
            description: report.description,
            older: report.createdAt,
            upvoteCount: report.upvoteCount,
            subscriberCount: report.likeCount,
          ),
      ],
    );
    if (masterId == null || !mounted) return;
    final master = targets.firstWhere((report) => report.id == masterId);
    final duplicateIds = [
      for (final report in targets)
        if (report.id != masterId) report.id,
    ];
    final duplicateCodes = [
      for (final report in targets)
        if (report.id != masterId) _codeFor(report.id, report.trackingCode),
    ];
    if (!await _confirmMerge(
      primaryCode: _codeFor(master.id, master.trackingCode),
      duplicateCodes: duplicateCodes,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _busyId = 'bulk-merge');
    try {
      final result = await _moderation.mergeGroup(
        primaryReportId: masterId,
        duplicateReportIds: duplicateIds,
      );
      if (!mounted) return;
      setState(() {
        _busyId = null;
        _selected.clear();
        _selecting = false;
      });
      final failedNote = result.failed.isEmpty
          ? ''
          : ' ${result.failed.length} could not be merged.';
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Merged ${result.mergedCount} reports into '
            '${_codeFor(master.id, master.trackingCode)}. '
            'Total: ${result.upvoteCount} upvotes, '
            '${result.subscriberCount} subscribers, '
            '${result.commentsMerged} comments moved.$failedNote',
          ),
        ),
      );
      await _load();
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not merge the reports. Try again.'),
        ),
      );
    }
  }

  Future<String?> _pickMaster({
    required String title,
    required List<_MasterOption> sides,
  }) {
    final tokens = NsColors.of(context);
    final sorted = [...sides]..sort((a, b) => a.older.compareTo(b.older));
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MasterPickerSheet(title: title, options: sorted),
    );
  }

  // ─── Selection helpers ────────────────────────────────────────────────────

  void _toggleSelecting() {
    setState(() {
      _selecting = !_selecting;
      _selected.clear();
    });
  }

  void _toggleSelected(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
  }

  Future<void> _openHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ModerationHistoryScreen(moderationService: _moderation),
      ),
    );
    if (mounted) await _load();
  }

  // ─── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final disputeCount = _reports.where((r) => r.isDisputePending).length;
    final holdCount = _reports
        .where((r) => r.isFlaggedSpam && !r.isMerged && !r.isDisputePending)
        .length;
    final visible = _reportsForTab();
    final filtersActive = _reasonFilter != null || _wardFilter != null;

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 4),
                child: Row(
                  children: [
                    NsBackButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Report moderation',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('open-moderation-history'),
                      tooltip: 'Moderation history',
                      onPressed: _openHistory,
                      icon: const Icon(Icons.history_rounded),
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('moderation-search'),
                        controller: _searchController,
                        onChanged: (value) => setState(() => _search = value),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Search reports',
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 20,
                          ),
                          suffixIcon: _search.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _search = '');
                                  },
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      key: const Key('moderation-filter'),
                      tooltip: 'Filter',
                      onPressed: _openFilterSheet,
                      icon: Icon(
                        filtersActive
                            ? Icons.filter_alt_rounded
                            : Icons.filter_alt_outlined,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _tabChip('all', 'All ${_reports.length}', 0),
                            const SizedBox(width: 6),
                            _tabChip('disputes', 'Disputes $disputeCount', 1),
                            const SizedBox(width: 6),
                            _tabChip('hold', 'On hold $holdCount', 2),
                          ],
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('moderation-select-toggle'),
                      onPressed: _toggleSelecting,
                      icon: Icon(
                        _selecting
                            ? Icons.close_rounded
                            : Icons.checklist_rounded,
                        size: 18,
                      ),
                      label: Text(_selecting ? 'Cancel' : 'Select'),
                    ),
                  ],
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
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        children: [
                          NsIosGroup(
                            children: [
                              NsIosRow(
                                key: const Key('open-duplicate-scan'),
                                icon: Icons.auto_awesome_rounded,
                                title: 'Find duplicates',
                                subtitle:
                                    'Scan all reports for duplicate groups',
                                chevron: true,
                                onTap: _openDuplicateScan,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          if (_loading)
                            const NsShimmer(
                              key: Key('moderation-loading'),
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
                            _emptyState(tokens)
                          else
                            NsIosGroup(
                              children: [
                                for (final report in visible)
                                  _buildRow(report, tokens),
                              ],
                            ),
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
      bottomNavigationBar: _selecting && _selected.isNotEmpty
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_selected.length} selected',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const Key('bulk-flag'),
                      onPressed: _busyId == null ? _flagMany : null,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                      ),
                      child: const Text('Flag 7 days'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      key: const Key('bulk-merge'),
                      onPressed: _selected.length >= 2 && _busyId == null
                          ? _mergeSelected
                          : null,
                      child: const Text('Merge'),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Future<void> _openDuplicateScan() async {
    await Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => DuplicateScanScreen(
          moderationService: _moderation,
          reportService: _reportsService,
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _openFilterSheet() async {
    final tokens = NsColors.of(context);
    final wards = _wardsInReports();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          void apply(VoidCallback change) {
            setState(change);
            setSheetState(() {});
          }

          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Filter reports',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: tokens.heading,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Reason',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _reasonChip('all', 'All', null, apply),
                      _reasonChip('spam', 'Spam', 'spam', apply),
                      _reasonChip('false', 'False', 'false', apply),
                      _reasonChip('abusive', 'Abusive', 'abusive', apply),
                    ],
                  ),
                  if (wards.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Ward',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _wardChip('all', 'All wards', null, apply),
                        for (final ward in wards)
                          _wardChip('$ward', 'Ward $ward', ward, apply),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('moderation-filter-done'),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _tabChip(String keyName, String label, int index) {
    final tokens = NsColors.of(context);
    final active = _tab == index;
    return ChoiceChip(
      key: Key('moderation-tab-$keyName'),
      label: Text(label),
      selected: active,
      onSelected: (_) => setState(() {
        _tab = index;
        _selecting = false;
        _selected.clear();
      }),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: active ? tokens.accentText : tokens.muted,
      ),
      selectedColor: tokens.mint,
    );
  }

  Widget _wardChip(
    String keyName,
    String label,
    int? ward,
    void Function(VoidCallback) apply,
  ) {
    final tokens = NsColors.of(context);
    final active = _wardFilter == ward;
    return ChoiceChip(
      key: Key('ward-filter-$keyName'),
      label: Text(label),
      selected: active,
      onSelected: (_) => apply(() => _wardFilter = ward),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: active ? tokens.accentText : tokens.muted,
      ),
      selectedColor: tokens.mint,
    );
  }

  Widget _reasonChip(
    String keyName,
    String label,
    String? reason,
    void Function(VoidCallback) apply,
  ) {
    final tokens = NsColors.of(context);
    final active = _reasonFilter == reason;
    return ChoiceChip(
      key: Key('reason-filter-$keyName'),
      label: Text(label),
      selected: active,
      onSelected: (_) => apply(() => _reasonFilter = reason),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: active ? tokens.accentText : tokens.muted,
      ),
      selectedColor: tokens.mint,
    );
  }

  Widget _emptyState(NsColors tokens) {
    final String text;
    if (_tab == 1) {
      text = 'No disputes waiting for review.';
    } else if (_tab == 2) {
      text = 'No reports on hold.';
    } else if (_reports.isEmpty) {
      text = 'No reports to moderate yet.';
    } else {
      text = 'No reports match this search or filter.';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: tokens.muted,
        ),
      ),
    );
  }

  Widget _buildRow(SubmittedReport report, NsColors tokens) {
    final busy =
        _busyId == report.id || _busyId == 'bulk' || _busyId == 'bulk-merge';
    final text = report.description.trim();
    final place = report.ward == null ? null : 'Ward ${report.ward}';
    final meta = [
      report.category.labelFor(language: 'en'),
      ?place,
      '${report.upvoteCount} upvotes',
    ].join(' · ');
    final selected = _selected.contains(report.id);
    final hasDispute =
        (report.disputeReason ?? '').isNotEmpty ||
        (report.disputeMessage ?? '').trim().isNotEmpty;

    return Container(
      key: Key('moderation-card-${report.id}'),
      color: selected ? tokens.mint.withValues(alpha: 0.35) : null,
      child: InkWell(
        onTap: _selecting ? () => _toggleSelected(report.id) : null,
        onLongPress: () {
          if (!_selecting) _toggleSelecting();
          _toggleSelected(report.id);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_selecting)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: Checkbox(
                      key: Key('select-report-${report.id}'),
                      value: selected,
                      onChanged: (_) => _toggleSelected(report.id),
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        NsChip(
                          label: report.trackingCode,
                          compact: true,
                          tone: NsChipTone.sky,
                        ),
                      ],
                    ),
                    if (text.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: tokens.heading,
                        ),
                      ),
                    ],
                    if (report.isMerged ||
                        report.isDisputePending ||
                        report.isFlaggedSpam) ...[
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          if (report.isMerged)
                            const NsChip(
                              label: 'Merged',
                              compact: true,
                              tone: NsChipTone.muted,
                            ),
                          if (report.isDisputePending)
                            const NsChip(
                              label: 'Hidden · dispute pending',
                              compact: true,
                              tone: NsChipTone.sun,
                            )
                          else if (report.isFlaggedSpam)
                            NsChip(
                              label: report.isOnHold
                                  ? 'On hold · ${report.holdDaysLeft()} days left'
                                  : 'Hidden · flagged',
                              compact: true,
                              tone: NsChipTone.sun,
                            ),
                        ],
                      ),
                    ],
                    if (hasDispute) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Author dispute: ${_disputeReasonLabel(report.disputeReason)}'
                        '${(report.disputeMessage ?? '').trim().isEmpty ? '' : ' — ${report.disputeMessage!.trim()}'}',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: tokens.ink,
                        ),
                      ),
                    ],
                    if (!report.isMerged && !_selecting) ...[
                      const SizedBox(height: 2),
                      _buildActions(report, tokens, busy),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActions(SubmittedReport report, NsColors tokens, bool busy) {
    final flagged = report.isFlaggedSpam;
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (report.isDisputePending) ...[
          TextButton(
            key: Key('restore-report-${report.id}'),
            onPressed: busy ? null : () => _resolve(report, 'restore'),
            child: const Text('Restore'),
          ),
          TextButton(
            key: Key('uphold-report-${report.id}'),
            onPressed: busy ? null : () => _resolve(report, 'uphold'),
            child: const Text('Uphold'),
          ),
        ],
        if (!flagged && !report.isDisputePending) ...[
          IconButton(
            key: Key('find-duplicates-${report.id}'),
            tooltip: 'Find duplicates',
            onPressed: busy ? null : () => _findDuplicates(report),
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: tokens.muted,
                  ),
          ),
          IconButton(
            key: Key('link-duplicate-${report.id}'),
            tooltip: 'Link duplicate',
            onPressed: busy ? null : () => _linkDuplicate(report),
            icon: Icon(Icons.call_merge_rounded, size: 18, color: tokens.muted),
          ),
          IconButton(
            key: Key('flag-spam-${report.id}'),
            tooltip: 'Flag',
            onPressed: busy ? null : () => _flag(report),
            icon: Icon(Icons.flag_rounded, size: 18, color: AppColors.error),
          ),
        ],
        if (!flagged)
          PopupMenuButton<String>(
            key: Key('more-moderate-${report.id}'),
            enabled: !busy,
            tooltip: 'More moderation actions',
            onSelected: (value) {
              switch (value) {
                case 'false':
                case 'abusive':
                  _flagWithReason(report, value);
                case 'false_bulk':
                case 'abusive_bulk':
                  _flagManyWithReason(
                    value == 'false_bulk' ? 'false' : 'abusive',
                  );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'false',
                child: Text('Flag as false report'),
              ),
              const PopupMenuItem(
                value: 'abusive',
                child: Text('Flag as abusive'),
              ),
              if (_selecting && _selected.isNotEmpty) ...[
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'false_bulk',
                  child: Text('Flag selected as false'),
                ),
                const PopupMenuItem(
                  value: 'abusive_bulk',
                  child: Text('Flag selected as abusive'),
                ),
              ],
            ],
            icon: Icon(Icons.more_vert_rounded, size: 20, color: tokens.muted),
          ),
      ],
    );
  }

  Future<void> _flagWithReason(SubmittedReport report, String reason) async {
    if (_busyId != null) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await _moderation.flag(
        reportId: report.id,
        reason: reason,
        trackingCode: report.trackingCode,
      );
      if (!mounted) return;
      setState(() => _busyId = null);
      final label = _reasonLabel(reason);
      final holdUntil = result.holdUntil;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${report.trackingCode} flagged as $label and hidden for '
            '${result.holdDays} days.'
            '${holdUntil == null ? '' : ' It will be deleted on ${_day(holdUntil)}.'}',
          ),
        ),
      );
      await _load();
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not flag the report. Try again.')),
      );
    }
  }

  Future<void> _flagManyWithReason(String reason) async {
    final targets = _reports.where((r) => _selected.contains(r.id)).toList();
    if (targets.isEmpty || _busyId != null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = 'bulk');
    var flagged = 0;
    var skipped = 0;
    for (final report in targets) {
      try {
        await _moderation.flag(
          reportId: report.id,
          reason: reason,
          trackingCode: report.trackingCode,
        );
        flagged += 1;
      } catch (_) {
        skipped += 1;
      }
    }
    if (!mounted) return;
    setState(() {
      _busyId = null;
      _selected.clear();
      _selecting = false;
    });
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          skipped == 0
              ? 'Flagged $flagged reports for 7 days.'
              : 'Flagged $flagged reports. $skipped could not be flagged.',
        ),
      ),
    );
    await _load();
  }
}

// ─── Sheets and helpers ───────────────────────────────────────────────────────

class _FlagChoice {
  const _FlagChoice({required this.reason, this.note});

  final String reason;
  final String? note;
}

class _FlagSheet extends StatefulWidget {
  const _FlagSheet({required this.reportCode, this.count = 1});

  final String reportCode;
  final int count;

  @override
  State<_FlagSheet> createState() => _FlagSheetState();
}

class _FlagSheetState extends State<_FlagSheet> {
  static const _reasons = <(String, String)>[
    ('spam', 'Spam'),
    ('false', 'False report'),
    ('abusive', 'Abusive'),
  ];

  final TextEditingController _note = TextEditingController();
  String _reason = 'spam';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final isBulk = widget.count > 1;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 18 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Flag ${widget.reportCode}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'The report hides now and is deleted after 7 days. A pending '
              'dispute pauses the delete. The author can dispute once, then '
              'appeal once.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final entry in _reasons)
                  ChoiceChip(
                    key: Key('flag-reason-${entry.$1}'),
                    label: Text(entry.$2),
                    selected: _reason == entry.$1,
                    onSelected: (_) => setState(() => _reason = entry.$1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('flag-note-field'),
              controller: _note,
              maxLines: 2,
              maxLength: 300,
              decoration: const InputDecoration(
                hintText: 'Note to the author (optional)',
              ),
            ),
            const SizedBox(height: 6),
            FilledButton(
              key: const Key('confirm-flag'),
              onPressed: () {
                final note = _note.text.trim();
                Navigator.of(context).pop(
                  _FlagChoice(
                    reason: _reason,
                    note: note.isEmpty ? null : note,
                  ),
                );
              },
              child: Text(
                isBulk ? 'Flag ${widget.count} reports' : 'Flag for 7 days',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DecisionChoice {
  const _DecisionChoice({required this.reason, this.note});

  final String reason;
  final String? note;
}

class _DecisionSheet extends StatefulWidget {
  const _DecisionSheet({required this.reportCode, required this.decision});

  final String reportCode;
  final String decision;

  @override
  State<_DecisionSheet> createState() => _DecisionSheetState();
}

class _DecisionSheetState extends State<_DecisionSheet> {
  static const _restoreReasons = <(String, String)>[
    ('valid_report', 'The report is valid'),
    ('wrong_flag', 'The flag was a mistake'),
  ];
  static const _upholdReasons = <(String, String)>[
    ('still_spam', 'Still spam'),
    ('still_false', 'Still a false report'),
    ('still_abusive', 'Still abusive'),
    ('insufficient_evidence', 'Not enough proof in the dispute'),
  ];

  final TextEditingController _note = TextEditingController();
  late String _reason = widget.decision == 'restore'
      ? _restoreReasons.first.$1
      : _upholdReasons.first.$1;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final restore = widget.decision == 'restore';
    final reasons = restore ? _restoreReasons : _upholdReasons;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 18 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              restore
                  ? 'Restore ${widget.reportCode}'
                  : 'Uphold flag on ${widget.reportCode}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Pick a reason. The author sees your reason and note.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 12),
            for (final entry in reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ChoiceChip(
                  key: Key('decision-reason-${entry.$1}'),
                  label: Text(entry.$2),
                  selected: _reason == entry.$1,
                  onSelected: (_) => setState(() => _reason = entry.$1),
                ),
              ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('decision-note-field'),
              controller: _note,
              maxLines: 2,
              maxLength: 300,
              decoration: const InputDecoration(
                hintText: 'Note to the author (optional)',
              ),
            ),
            const SizedBox(height: 6),
            FilledButton(
              key: const Key('confirm-decision'),
              onPressed: () {
                final note = _note.text.trim();
                Navigator.of(context).pop(
                  _DecisionChoice(
                    reason: _reason,
                    note: note.isEmpty ? null : note,
                  ),
                );
              },
              child: Text(restore ? 'Restore report' : 'Uphold flag'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MasterOption {
  const _MasterOption({
    required this.id,
    required this.code,
    required this.description,
    required this.older,
    this.upvoteCount = 0,
    this.subscriberCount = 0,
  });

  final String id;
  final String code;
  final String description;
  final DateTime older;
  final int upvoteCount;
  final int subscriberCount;
}

class _MasterPickerSheet extends StatefulWidget {
  const _MasterPickerSheet({required this.title, required this.options});

  final String title;
  final List<_MasterOption> options;

  @override
  State<_MasterPickerSheet> createState() => _MasterPickerSheetState();
}

class _MasterPickerSheetState extends State<_MasterPickerSheet> {
  late String _masterId = widget.options.first.id;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.75;
    final duplicates = widget.options.length - 1;
    final totalUpvotes = widget.options.fold<int>(
      0,
      (sum, option) => sum + option.upvoteCount,
    );
    final totalSubscribers = widget.options.fold<int>(
      0,
      (sum, option) => sum + option.subscriberCount,
    );
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Pick the master report. The other $duplicates reports merge '
                'into it. Upvotes, subscribers and comments move to the master.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'After merge: $totalUpvotes upvotes · '
                '$totalSubscribers subscribers',
                key: const Key('merge-preview-totals'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final option in widget.options)
                      InkWell(
                        key: Key('master-option-${option.id}'),
                        onTap: () => setState(() => _masterId = option.id),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _masterId == option.id
                                    ? Icons.radio_button_checked_rounded
                                    : Icons.radio_button_off_rounded,
                                size: 20,
                                color: _masterId == option.id
                                    ? tokens.accentText
                                    : tokens.muted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      option.code,
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.heading,
                                      ),
                                    ),
                                    if (option.description.isNotEmpty)
                                      Text(
                                        option.description,
                                        maxLines: 2,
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
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: const Key('confirm-group-merge'),
                onPressed: () => Navigator.of(context).pop(_masterId),
                child: Text('Use as master and merge $duplicates'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LinkDuplicateDialog extends StatefulWidget {
  const _LinkDuplicateDialog({required this.reportCode});

  final String reportCode;

  @override
  State<_LinkDuplicateDialog> createState() => _LinkDuplicateDialogState();
}

class _LinkDuplicateDialogState extends State<_LinkDuplicateDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Link ${widget.reportCode} to a master report'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Enter the tracking code of the primary master report. '
            'This report will be merged into it and hidden from public view.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('link-duplicate-field'),
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(hintText: 'NS-XXXXXX'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirm-link-duplicate'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class _MergeChoice {
  const _MergeChoice({
    required this.primaryId,
    required this.primaryCode,
    required this.duplicateId,
    required this.duplicateCode,
  });

  final String primaryId;
  final String primaryCode;
  final String duplicateId;
  final String duplicateCode;
}
