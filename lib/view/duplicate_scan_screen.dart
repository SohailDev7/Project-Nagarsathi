import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/moderation_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_shimmer.dart';

/// Shimmer cards that match the scan control and a duplicate group.
class _ScanSkeleton extends StatelessWidget {
  const _ScanSkeleton();

  @override
  Widget build(BuildContext context) {
    return NsShimmer(
      key: const Key('duplicate-scan-loading'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const NsSkeletonCard(
            radius: 18,
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NsSkeletonLine(widthFactor: 0.5),
                SizedBox(height: 10),
                NsSkeletonLine(widthFactor: 0.9, height: 10),
                SizedBox(height: 14),
                NsSkeletonBox(height: 44, radius: 12),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (var index = 0; index < 3; index++) ...[
            if (index > 0) const SizedBox(height: 10),
            const NsSkeletonCard(
              radius: 18,
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NsSkeletonLine(widthFactor: 0.45),
                  SizedBox(height: 10),
                  Row(
                    children: [
                      NsSkeletonBox(width: 52, height: 52, radius: 10),
                      SizedBox(width: 8),
                      NsSkeletonBox(width: 52, height: 52, radius: 10),
                      SizedBox(width: 8),
                      NsSkeletonBox(width: 52, height: 52, radius: 10),
                    ],
                  ),
                  SizedBox(height: 10),
                  NsSkeletonLine(widthFactor: 0.75, height: 10),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Super admin screen that scans reports for possible duplicates and lists the
/// duplicate groups so the admin can merge them.
class DuplicateScanScreen extends StatefulWidget {
  const DuplicateScanScreen({
    super.key,
    this.moderationService,
    this.reportService,
  });

  final ModerationService? moderationService;
  final ReportService? reportService;

  @override
  State<DuplicateScanScreen> createState() => _DuplicateScanScreenState();
}

class _DuplicateScanScreenState extends State<DuplicateScanScreen> {
  late final ModerationService _moderation =
      widget.moderationService ?? ModerationService.instance;
  late final ReportService _reportsService =
      widget.reportService ?? ReportService.instance;
  final Map<String, SubmittedReport> _stats = {};

  DuplicateScanState? _scan;
  List<DuplicatePair> _pairs = const [];
  bool _loading = true;
  bool _scanning = false;
  String? _pairBusyId;

  @override
  void initState() {
    super.initState();
    _loadStatus();
    _loadStats();
  }

  Future<void> _loadStats() async {
    try {
      final reports = await _reportsService.moderationReports(limit: 200);
      if (!mounted) return;
      setState(() {
        for (final report in reports) {
          _stats[report.id] = report;
        }
      });
    } catch (_) {
      // Totals are optional; the scan still works without them.
    }
  }

  Future<void> _loadStatus() async {
    try {
      final snapshot = await _moderation.duplicateScanStatus();
      if (!mounted) return;
      setState(() {
        _scan = snapshot.scan;
        _pairs = snapshot.pairs;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _startScan() async {
    if (_scanning) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _scanning = true);
    try {
      var state = _scan;
      final resumable =
          state != null &&
          (state.status == 'running' || state.status == 'error');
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
      await _loadStatus();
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

  List<_DuplicateCluster> _buildClusters() {
    if (_pairs.isEmpty) return const [];
    final parent = <String, String>{};
    String find(String id) {
      var root = id;
      while (parent[root] != null && parent[root] != root) {
        root = parent[root]!;
      }
      parent[id] = root;
      return root;
    }

    void union(String a, String b) {
      parent.putIfAbsent(a, () => a);
      parent.putIfAbsent(b, () => b);
      final ra = find(a);
      final rb = find(b);
      if (ra != rb) parent[rb] = ra;
    }

    for (final pair in _pairs) {
      union(pair.reportA.reportId, pair.reportB.reportId);
    }
    final groups = <String, List<DuplicatePair>>{};
    for (final pair in _pairs) {
      final root = find(pair.reportA.reportId);
      groups.putIfAbsent(root, () => []).add(pair);
    }
    final clusters = <_DuplicateCluster>[];
    for (final entry in groups.entries) {
      final byId = <String, DuplicatePairSide>{};
      for (final pair in entry.value) {
        byId.putIfAbsent(pair.reportA.reportId, () => pair.reportA);
        byId.putIfAbsent(pair.reportB.reportId, () => pair.reportB);
      }
      clusters.add(
        _DuplicateCluster(
          key: entry.key,
          pairs: entry.value,
          sides: byId.values.toList(),
        ),
      );
    }
    return clusters;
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

  Future<void> _mergeCluster(_DuplicateCluster cluster, String masterId) async {
    final master = cluster.sides.firstWhere(
      (side) => side.reportId == masterId,
    );
    final duplicates = [
      for (final side in cluster.sides)
        if (side.reportId != masterId) side,
    ];
    if (duplicates.isEmpty) return;
    if (!await _confirmMerge(
      primaryCode: master.code,
      duplicateCodes: [for (final side in duplicates) side.code],
    )) {
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _pairBusyId = cluster.pairs.first.pairId);
    try {
      if (duplicates.length == 1) {
        final result = await _moderation.merge(
          primaryReportId: master.reportId,
          duplicateReportId: duplicates.first.reportId,
          primaryTrackingCode: master.code,
          duplicateTrackingCode: duplicates.first.code,
        );
        if (!mounted) return;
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
          primaryReportId: master.reportId,
          duplicateReportIds: [for (final side in duplicates) side.reportId],
        );
        if (!mounted) return;
        final failedNote = result.failed.isEmpty
            ? ''
            : ' ${result.failed.length} could not be merged.';
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Merged ${result.mergedCount} reports into '
              '${result.primaryTrackingCode.isEmpty ? master.code : result.primaryTrackingCode}. '
              'Total: ${result.upvoteCount} upvotes, '
              '${result.subscriberCount} subscribers, '
              '${result.commentsMerged} comments moved.$failedNote',
            ),
          ),
        );
      }
      for (final pair in cluster.pairs) {
        try {
          await _moderation.resolveDuplicatePair(
            pairId: pair.pairId,
            outcome: 'merged',
          );
        } catch (_) {
          // The merge already worked; the pair list refreshes on reload.
        }
      }
      if (!mounted) return;
      setState(() {
        _pairBusyId = null;
        final resolvedIds = {for (final pair in cluster.pairs) pair.pairId};
        _pairs = [
          for (final pair in _pairs)
            if (!resolvedIds.contains(pair.pairId)) pair,
        ];
      });
    } on ModerationException catch (error) {
      if (!mounted) return;
      setState(() => _pairBusyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _pairBusyId = null);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not merge the reports. Try again.'),
        ),
      );
    }
  }

  Future<void> _dismissCluster(_DuplicateCluster cluster) async {
    for (final pair in cluster.pairs) {
      await _resolvePair(pair, 'dismissed');
    }
  }

  /// Upvotes and subscribers for one report side, when the report is loaded.
  (int, int) _statsFor(String reportId) {
    final report = _stats[reportId];
    if (report == null) return (0, 0);
    return (report.upvoteCount, report.likeCount);
  }

  Future<void> _pickAndMerge(_DuplicateCluster cluster) async {
    final tokens = NsColors.of(context);
    final count = cluster.sides.length;
    final sides = [...cluster.sides]
      ..sort(
        (a, b) => (a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
            .compareTo(b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)),
      );
    final options = [
      for (final side in sides)
        _MasterOption(
          id: side.reportId,
          code: side.code,
          description: side.description,
          upvoteCount: _statsFor(side.reportId).$1,
          subscriberCount: _statsFor(side.reportId).$2,
        ),
    ];
    final masterId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _MasterPickerSheet(
        title: 'Merge $count duplicates',
        options: options,
      ),
    );
    if (masterId == null || !mounted) return;
    await _mergeCluster(cluster, masterId);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final clusters = _buildClusters();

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
                      child: Text(
                        'Find duplicates',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _loadStatus,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      children: [
                        if (_loading)
                          const _ScanSkeleton()
                        else ...[
                          _buildScanCard(tokens),
                          const SizedBox(height: 16),
                          if (clusters.isEmpty)
                            Text(
                              'No duplicate groups yet. Run a scan to check reports.',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            )
                          else ...[
                            Text(
                              'Duplicate groups (${clusters.length})',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: tokens.heading,
                              ),
                            ),
                            const SizedBox(height: 8),
                            for (final cluster in clusters)
                              _buildClusterCard(cluster, tokens),
                          ],
                        ],
                      ],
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
        ? 'Checks every report for possible duplicates, then lists the groups '
              'for you to merge.'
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
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline),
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
                    fontWeight: FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const Key('scan-all-duplicates'),
                onPressed: _scanning ? null : _startScan,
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
          ],
        ],
      ),
    );
  }

  Widget _buildClusterCard(_DuplicateCluster cluster, NsColors tokens) {
    final busy = cluster.pairs.any((pair) => _pairBusyId == pair.pairId);
    final top = cluster.pairs.first;
    final count = cluster.sides.length;

    return Container(
      key: Key('duplicate-cluster-${cluster.key}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              NsChip(
                label: '$count reports',
                compact: true,
                tone: NsChipTone.sky,
              ),
              NsChip(
                label: '${cluster.confidencePercent}% match',
                compact: true,
                tone: cluster.confidencePercent >= 75
                    ? NsChipTone.green
                    : NsChipTone.sun,
              ),
              if (cluster.category.isNotEmpty)
                NsChip(
                  label: cluster.category,
                  compact: true,
                  tone: NsChipTone.muted,
                ),
            ],
          ),
          if (top.reason.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              top.reason,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
          const SizedBox(height: 8),
          for (final side in cluster.sides)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      NsChip(
                        label: side.code,
                        compact: true,
                        tone: NsChipTone.sky,
                      ),
                      if (side.ward != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          'Ward ${side.ward}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (side.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      side.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 6,
            runSpacing: 4,
            children: [
              TextButton(
                key: Key('dismiss-cluster-${cluster.key}'),
                onPressed: busy ? null : () => _dismissCluster(cluster),
                child: const Text('Not duplicates'),
              ),
              FilledButton(
                key: Key('merge-cluster-${cluster.key}'),
                onPressed: busy || count < 2
                    ? null
                    : () => _pickAndMerge(cluster),
                child: Text('Merge ${count - 1} duplicates'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MasterOption {
  const _MasterOption({
    required this.id,
    required this.code,
    required this.description,
    this.upvoteCount = 0,
    this.subscriberCount = 0,
  });

  final String id;
  final String code;
  final String description;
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
                  fontWeight: FontWeight.w700,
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
                  fontWeight: FontWeight.w700,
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
                                        fontWeight: FontWeight.w700,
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
                                          fontWeight: FontWeight.w500,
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

class _DuplicateCluster {
  _DuplicateCluster({
    required this.key,
    required this.pairs,
    required this.sides,
  });

  final String key;
  final List<DuplicatePair> pairs;
  final List<DuplicatePairSide> sides;

  int get confidencePercent {
    var best = 0;
    for (final pair in pairs) {
      if (pair.confidencePercent > best) best = pair.confidencePercent;
    }
    return best;
  }

  String get category {
    for (final pair in pairs) {
      if (pair.category.isNotEmpty) return pair.category;
    }
    return '';
  }
}
