import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/admin_officer_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';

/// Super admin screen that lists feed posts so the admin can pick one and
/// delete it. The worker removes the report, its comments and its media.
class FeedPostDeleteScreen extends StatefulWidget {
  const FeedPostDeleteScreen({super.key, this.service, this.reportService});

  final AdminOfficerService? service;
  final ReportService? reportService;

  @override
  State<FeedPostDeleteScreen> createState() => _FeedPostDeleteScreenState();
}

class _FeedPostDeleteScreenState extends State<FeedPostDeleteScreen> {
  late final AdminOfficerService _service =
      widget.service ?? AdminOfficerService();
  late final ReportService _reports = widget.reportService ?? ReportService();

  List<SubmittedReport> _posts = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // moderationReports keeps flagged, hidden and merged posts too, so an
      // admin can still find and delete a post that moderation hid.
      final posts = await _reports.moderationReports(limit: 100);
      if (!mounted) return;
      setState(() {
        _posts = posts;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load feed posts.';
      });
    }
  }

  Future<void> _delete(SubmittedReport report) async {
    if (_busyId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this feed post?'),
        content: Text(
          'Post ${report.trackingCode} will be removed from the feed with its '
          'comments, likes and photos. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-feed-post'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete post'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = report.id);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.deleteFeedPost(reportId: report.id);
      if (!mounted) return;
      setState(() {
        _posts = _posts.where((post) => post.id != report.id).toList();
        _busyId = null;
      });
      messenger.showSnackBar(
        SnackBar(content: Text('Post ${report.trackingCode} deleted.')),
      );
    } on AdminOfficerException catch (error) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busyId = null);
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete the feed post.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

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
                            'Delete feed post',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            'Pick a post from the feed to delete it',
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
                      else if (_posts.isEmpty)
                        Text(
                          'No feed posts to show.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        )
                      else
                        for (final post in _posts)
                          _FeedPostCard(
                            report: post,
                            busy: _busyId == post.id,
                            onDelete: () => _delete(post),
                          ),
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
}

class _FeedPostCard extends StatelessWidget {
  const _FeedPostCard({
    required this.report,
    required this.busy,
    required this.onDelete,
  });

  final SubmittedReport report;
  final bool busy;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final text = report.description.trim();

    return Container(
      key: Key('feed-post-${report.id}'),
      margin: const EdgeInsets.only(bottom: 10),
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
              NsChip(label: report.trackingCode, compact: true),
            ],
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              text,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Status: ${report.status.replaceAll('_', ' ')}'
            '${report.isFlaggedSpam ? ' · flagged ${report.moderationReason ?? 'hidden'}' : ''}'
            '${report.isHiddenFromPublic && !report.isFlaggedSpam ? ' · hidden' : ''}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: Key('delete-feed-post-${report.id}'),
              onPressed: busy ? null : onDelete,
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              icon: busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline_rounded, size: 18),
              label: Text(busy ? 'Deleting…' : 'Delete post'),
            ),
          ),
        ],
      ),
    );
  }
}
