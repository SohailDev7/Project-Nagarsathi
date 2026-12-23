import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/moderation_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';

/// Super admin moderation tool.
///
/// Lists every report, including hidden, flagged and merged ones. An admin can
/// ask the moderation worker for AI duplicate suggestions, link a duplicate to a
/// primary master report, flag spam/false/abusive reports with one tap, and
/// review disputes raised from the warning notice.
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

  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;
  DuplicateScanState? _scan;
  List<DuplicatePair> _pairs = const [];
  bool _scanning = false;
  String? _pairBusyId;

  @override
  void initState() {
    super.initState();
    _load();
    _loadDuplicateStatus();
  }

  // ─── Batch duplicate scan ─────────────────────────────────────────────────

  Future<void> _loadDuplicateStatus() async {
    try {
      final snapshot = await _moderation.duplicateScanStatus();
      if (!mounted) return;
      setState(() {
        _scan = snapshot.scan;
        _pairs = snapshot.pairs;
      });
    } catch (_) {
      // The scan list is optional; keep the report list usable on failure.
    }
  }

  Future<void> _startDuplicateScan() async {
    if (_scanning) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _scanning = true);
    try {
      var state = _scan;
      final resumable =
          state != null && (state.status == 'running' || state.status == 'error');
      if (!resumable) {
        state = await _moderation.startDuplicateScan();
        if (!mounted) return;
        setState(() => _scan = state);
      }
      while (mounted && (state == null || state.status == 'running')) {
        final next = await _moderation.stepDuplicateScan();
        if (!mounted) return;
        state = next;
        setState(() => _scan = state);
        if (next == null) break;
        if (next.status == 'running') {
          await Future<void>.delayed(const Duration(milliseconds: 150));
          continue;
        }
        if (next.hasError) {
          messenger.showSnackBar(
            SnackBar(content: Text(next.error ?? 'Duplicate scan stopped.')),
          );
        }
        break;
      }
      if (!mounted) return;
      setState(() => _scanning = false);
      if (state?.isDone == true) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Scan finished. ${state!.pairsFound} possible duplicate '
              'pairs found.',
            ),
          ),
        );
      }
      await _loadDuplicateStatus();
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _scanning = false);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _scanning = false);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not run the duplicate scan. Try again.'),
        ),
      );
    }
  }

  Future<void> _resolvePair(DuplicatePair pair, String outcome) async {
    if (_pairBusyId != null) return;
    setState(() => _pairBusyId = pair.pairId);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _moderation.resolveDuplicatePair(
        pairId: pair.pairId,
        outcome: outcome,
      );
      if (!mounted) return;
      setState(() {
        _pairBusyId = null;
        _pairs = [
          for (final item in _pairs)
            if (item.pairId != pair.pairId) item,
        ];
      });
      if (outcome == 'dismissed') {
        messenger.showSnackBar(
          const SnackBar(content: Text('Pair marked as not a duplicate.')),
        );
      }
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _pairBusyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _pairBusyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not update the pair. Try again.')),
      );
    }
  }

  Future<void> _mergePair(DuplicatePair pair, {required bool keepA}) async {
    if (_pairBusyId != null) return;
    final master = keepA ? pair.reportA : pair.reportB;
    final duplicate = keepA ? pair.reportB : pair.reportA;
    setState(() => _pairBusyId = pair.pairId);
    final merged = await _merge(
      primaryId: master.reportId,
      primaryCode: master.code,
      duplicateId: duplicate.reportId,
      duplicateCode: duplicate.code,
    );
    if (!mounted) return;
    if (merged) {
      try {
        await _moderation.resolveDuplicatePair(
          pairId: pair.pairId,
          outcome: 'merged',
        );
        if (!mounted) return;
        setState(() {
          _pairs = [
            for (final item in _pairs)
              if (item.pairId != pair.pairId) item,
          ];
        });
      } catch (_) {
        // The merge already worked; the pair list refreshes on reload.
      }
    }
    if (mounted) setState(() => _pairBusyId = null);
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

  // ─── AI duplicate check ───────────────────────────────────────────────────

  Future<void> _findDuplicates(SubmittedReport report) async {
    if (_busyId != null) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final matches = await _moderation.findDuplicates(report.id);
      if (!mounted) return;
      setState(() => _busyId = null);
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
        border: Border.all(color: tokens.hairline, width: 1),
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

  Future<bool> _merge({
    required String primaryId,
    required String primaryCode,
    required String duplicateId,
    required String duplicateCode,
  }) async {
    if (_busyId != null) return false;
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Merge $duplicateCode into $primaryCode?'),
        content: Text(
          'Upvotes, comments and subscribers from $duplicateCode move to '
          '$primaryCode. $duplicateCode is hidden from public view. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-merge-duplicate'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Merge reports'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;

    setState(() => _busyId = duplicateId);
    try {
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
            '${result.primaryTrackingCode}. '
            'Total: ${result.upvoteCount} upvotes, '
            '${result.subscriberCount} subscribers, '
            '${result.commentsMerged} comments moved.',
          ),
        ),
      );
      await _load();
      await _loadDuplicateStatus();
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
        const SnackBar(content: Text('Could not merge the reports. Try again.')),
      );
      return false;
    }
  }

  // ─── One-click flag ───────────────────────────────────────────────────────

  Future<void> _flag(SubmittedReport report, String reason) async {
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
      final label = switch (reason) {
        'false' => 'a false report',
        'abusive' => 'abusive content',
        _ => 'spam',
      };
      final emailNote = switch (result.emailStatus) {
        'sent' => ' and by email.',
        'failed' => ' (email failed).',
        _ => ' (no email on file).',
      };
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${report.trackingCode} flagged as $label and hidden from public '
            'view. Warning sent in the app$emailNote',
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

  // ─── Dispute outcome ──────────────────────────────────────────────────────

  Future<void> _resolve(SubmittedReport report, String decision) async {
    if (_busyId != null) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _moderation.resolveDispute(
        reportId: report.id,
        decision: decision,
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
        const SnackBar(content: Text('Could not save the decision. Try again.')),
      );
    }
  }

  // ─── UI ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final hiddenCount = _reports.where((r) => r.isHiddenFromPublic).length;
    final disputeCount = _reports.where((r) => r.isDisputePending).length;

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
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
                            'Report moderation',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            _loading
                                ? 'Loading reports…'
                                : '${_reports.length} reports · '
                                      '$hiddenCount hidden · '
                                      '$disputeCount disputes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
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
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      _buildScanCard(tokens),
                      if (_pairs.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildPairsSection(tokens),
                      ],
                      const SizedBox(height: 14),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(child: CircularProgressIndicator()),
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
                      else if (_reports.isEmpty)
                        Text(
                          'No reports to moderate yet.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        )
                      else
                        for (final report in _reports)
                          _buildCard(report, tokens),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScanCard(NsColors tokens) {
    final scan = _scan;
    final canContinue =
        scan != null && (scan.status == 'running' || scan.status == 'error');
    final label = _scanning
        ? 'Scanning…'
        : canContinue
        ? 'Continue scan'
        : 'Scan all reports';
    final failed = !_scanning && scan != null && scan.hasError;
    final statusText = _scanning
        ? 'Checking reports in small batches… ${scan?.scanned ?? 0} checked.'
        : scan == null
        ? 'Checks every report for possible duplicates, then lists the pairs '
              'for you to review.'
        : scan.status == 'done'
        ? 'Last scan finished. ${scan.scanned} reports checked · '
              '${scan.pairsFound} pairs found.'
        : scan.status == 'running'
        ? 'Scan paused. ${scan.scanned} reports checked · '
              '${scan.pairsFound} pairs found.'
        : scan.hasError
        ? (scan.error ?? 'The last scan stopped before it finished.')
        : '${scan.scanned} reports checked · ${scan.pairsFound} pairs found.';

    return Container(
      key: const Key('duplicate-scan-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Duplicate scan',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('scan-all-duplicates'),
                onPressed: _scanning ? null : _startDuplicateScan,
                icon: _scanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.travel_explore_rounded, size: 18),
                label: Text(label),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            statusText,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: failed ? AppColors.error : tokens.muted,
            ),
          ),
          if (_scanning) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
            const SizedBox(height: 4),
            Text(
              'Keep this screen open. You can stop any time; the next tap on '
              'Continue scan resumes from where it stopped.',
              style: TextStyle(
                fontSize: 11,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPairsSection(NsColors tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Duplicate pairs (${_pairs.length})',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: tokens.heading,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Review each pair. Merge the one that is a real duplicate, or mark it '
          'as not a duplicate to remove it from this list.',
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 10),
        for (final pair in _pairs) _buildPairCard(pair, tokens),
      ],
    );
  }

  Widget _buildPairCard(DuplicatePair pair, NsColors tokens) {
    final busy = _pairBusyId == pair.pairId;
    final a = pair.reportA;
    final b = pair.reportB;

    String sideMeta(DuplicatePairSide side) {
      final parts = <String>[
        if (side.ward != null) 'Ward ${side.ward}',
        if (side.createdAt != null)
          side.createdAt!.toLocal().toIso8601String().split('T').first,
      ];
      return parts.join(' · ');
    }

    Widget sideBlock(DuplicatePairSide side) {
      final meta = sideMeta(side);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NsChip(label: side.code, compact: true, tone: NsChipTone.sky),
          if (side.description.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              side.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              meta,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      );
    }

    return Container(
      key: Key('duplicate-pair-${pair.pairId}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              NsChip(
                label: '${pair.confidencePercent}% match',
                compact: true,
                tone: pair.confidencePercent >= 75
                    ? NsChipTone.green
                    : NsChipTone.sun,
              ),
              if (pair.category.isNotEmpty)
                NsChip(
                  label: pair.category,
                  compact: true,
                  tone: NsChipTone.muted,
                ),
            ],
          ),
          if (pair.reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              pair.reason,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ],
          const SizedBox(height: 10),
          sideBlock(a),
          const SizedBox(height: 6),
          Center(
            child: Icon(Icons.link_rounded, size: 18, color: tokens.muted),
          ),
          const SizedBox(height: 6),
          sideBlock(b),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                key: Key('merge-pair-into-${pair.pairId}'),
                onPressed: busy ? null : () => _mergePair(pair, keepA: true),
                child: Text('Merge ${b.code} into ${a.code}'),
              ),
              OutlinedButton(
                key: Key('merge-pair-master-${pair.pairId}'),
                onPressed: busy ? null : () => _mergePair(pair, keepA: false),
                child: Text('Make ${b.code} master'),
              ),
              TextButton(
                key: Key('dismiss-pair-${pair.pairId}'),
                onPressed: busy ? null : () => _resolvePair(pair, 'dismissed'),
                child: const Text('Not duplicate'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCard(SubmittedReport report, NsColors tokens) {
    final busy = _busyId == report.id;
    final text = report.description.trim();
    final place = report.ward == null ? null : 'Ward ${report.ward}';
    final meta = [
      report.category.labelFor(language: 'en'),
      ?place,
      '${report.upvoteCount} upvotes',
      '${report.likeCount} subscribers',
    ].join(' · ');

    return Container(
      key: Key('moderation-card-${report.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.category.labelFor(language: 'en'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  NsChip(
                    label: report.trackingCode,
                    compact: true,
                    tone: NsChipTone.sky,
                  ),
                  if (report.isMerged)
                    const NsChip(
                      label: 'Merged',
                      compact: true,
                      tone: NsChipTone.muted,
                    ),
                  if (report.isFlaggedSpam)
                    NsChip(
                      label: report.isDisputePending
                          ? 'Hidden · dispute pending'
                          : 'Hidden · flagged',
                      compact: true,
                      tone: NsChipTone.sun,
                    ),
                ],
              ),
            ],
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            meta,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Status: ${report.status.replaceAll('_', ' ')}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          if (report.isMerged) ...[
            const SizedBox(height: 4),
            Text(
              'Merged into ${report.mergedIntoCode ?? report.mergedInto}. '
              'Hidden from public view.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ],
          if (report.isFlaggedSpam) ...[
            const SizedBox(height: 4),
            Text(
              'Flagged as ${report.moderationReason ?? 'spam'}'
              '${report.disputeStatus == null ? '' : ' · dispute: ${report.disputeStatus}'}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppColors.error,
              ),
            ),
          ],
          if ((report.disputeMessage ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Author note: ${report.disputeMessage!.trim()}',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
          if ((report.moderationNote ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Admin note: ${report.moderationNote!.trim()}',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
          if (!report.isMerged)
            Align(
              alignment: Alignment.centerRight,
              child: _buildActions(report, tokens, busy),
            ),
        ],
      ),
    );
  }

  Widget _buildActions(SubmittedReport report, NsColors tokens, bool busy) {
    final flagged = report.isFlaggedSpam;
    return Wrap(
      spacing: 4,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        if (!flagged) ...[
          TextButton.icon(
            key: Key('find-duplicates-${report.id}'),
            onPressed: busy ? null : () => _findDuplicates(report),
            icon: busy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_rounded, size: 18),
            label: Text(busy ? 'Checking…' : 'Find duplicates'),
          ),
          TextButton.icon(
            key: Key('flag-spam-${report.id}'),
            onPressed: busy ? null : () => _flag(report, 'spam'),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            icon: const Icon(Icons.flag_rounded, size: 18),
            label: const Text('Flag spam'),
          ),
          TextButton.icon(
            key: Key('link-duplicate-${report.id}'),
            onPressed: busy ? null : () => _linkDuplicate(report),
            icon: const Icon(Icons.call_merge_rounded, size: 18),
            label: const Text('Link duplicate'),
          ),
        ],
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
        PopupMenuButton<String>(
          key: Key('more-moderate-${report.id}'),
          enabled: !busy,
          tooltip: 'More moderation actions',
          onSelected: (value) {
            switch (value) {
              case 'false':
              case 'abusive':
                _flag(report, value);
              case 'restore':
                _resolve(report, 'restore');
              case 'uphold':
                _resolve(report, 'uphold');
            }
          },
          itemBuilder: (_) => [
            if (!flagged || report.moderationReason != 'false')
              const PopupMenuItem(
                value: 'false',
                child: Text('Flag as false report'),
              ),
            if (!flagged || report.moderationReason != 'abusive')
              const PopupMenuItem(
                value: 'abusive',
                child: Text('Flag as abusive'),
              ),
            if (flagged) const PopupMenuDivider(),
            if (flagged)
              const PopupMenuItem(
                value: 'restore',
                child: Text('Restore to public view'),
              ),
            if (flagged)
              const PopupMenuItem(
                value: 'uphold',
                child: Text('Uphold flag'),
              ),
          ],
          icon: Icon(Icons.more_vert_rounded, size: 20, color: tokens.muted),
        ),
      ],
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
