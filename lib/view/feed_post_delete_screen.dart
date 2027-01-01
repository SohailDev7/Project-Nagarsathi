import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/admin_officer_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_shimmer.dart';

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

  final TextEditingController _searchController = TextEditingController();

  List<SubmittedReport> _posts = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;
  String _query = '';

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
      _loading = true;
      _error = null;
    });
    try {
      final posts = await _reports.allReports(limit: 100);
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

  List<SubmittedReport> _visible() {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return _posts;
    return [
      for (final post in _posts)
        if ([
          post.trackingCode,
          post.description,
          post.category.labelFor(language: 'en'),
        ].join(' ').toLowerCase().contains(query))
          post,
    ];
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
    final visible = _visible();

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
                        'Delete feed post',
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
                  key: const Key('feed-post-search'),
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search code, category or text',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                          ),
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
                              key: Key('feed-posts-loading'),
                              child: NsSkeletonListCard(
                                rows: 5,
                                leadingSize: 34,
                                trailing: false,
                              ),
                            )
                          else if (_error != null)
                            _Message(text: _error!)
                          else if (visible.isEmpty)
                            _Message(
                              text: _posts.isEmpty
                                  ? 'No feed posts to show.'
                                  : 'No posts match this search.',
                            )
                          else
                            _PostGroup(
                              children: [
                                for (final post in visible)
                                  _FeedPostRow(
                                    report: post,
                                    busy: _busyId == post.id,
                                    onDelete: () => _delete(post),
                                  ),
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
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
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
}

class _PostGroup extends StatelessWidget {
  const _PostGroup({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.hairline),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 14, color: tokens.hairline),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _FeedPostRow extends StatelessWidget {
  const _FeedPostRow({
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
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        report.category.labelFor(language: 'en'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    NsChip(label: report.trackingCode, compact: true),
                  ],
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            key: Key('delete-feed-post-${report.id}'),
            tooltip: 'Delete post',
            onPressed: busy ? null : onDelete,
            icon: busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: AppColors.error,
                  ),
          ),
        ],
      ),
    );
  }
}
