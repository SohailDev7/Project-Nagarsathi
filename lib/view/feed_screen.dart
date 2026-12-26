import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/feed_view_model.dart';
import '../constants/app_strings.dart';
import '../model/citizen_avatar.dart';
import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/municipality.dart';
import '../model/report_comment.dart';
import '../repo/anonymous_identity_service.dart';
import '../model/user_profile.dart';
import '../repo/category_service.dart';
import '../repo/comment_service.dart';
import '../repo/location_service.dart';
import '../repo/profile_service.dart';
import '../repo/report_service.dart';
import '../constants/app_theme.dart';
import '../widgets/feed_detail_sheet.dart';
import '../widgets/feed_filter_bar.dart';
import '../widgets/feed_shared.dart';
import '../widgets/feed_story_card.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/ns_ward_notice_card.dart';
import '../widgets/report_actions_sheet.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'citizen_profile_screen.dart';
import 'edit_report_screen.dart';
import 'map_screen.dart';
import 'report_timeline_screen.dart';

/// The community feed: a large title, one row of filters, then a stack of
/// full-bleed story cards. Each card is a photo with its report written over
/// the bottom of it, so the picture leads and the words follow.
class FeedScreen extends StatelessWidget {
  const FeedScreen({
    super.key,
    this.reportService,
    this.onOpenMap,
    this.onOpenProfile,
    this.showBottomNav = true,
  });

  /// Overridable for widget tests.
  final ReportService? reportService;

  /// Optional navigation callbacks provided when opened from Home.
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenProfile;

  /// False when the screen is hosted inside the persistent tab shell, which
  /// owns the single bottom navigation bar.
  final bool showBottomNav;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<FeedViewModel>(
      create: (_) => FeedViewModel(reportService: reportService)..start(),
      child: _FeedView(
        onOpenMap: onOpenMap,
        onOpenProfile: onOpenProfile,
        showBottomNav: showBottomNav,
      ),
    );
  }
}

class _FeedView extends StatefulWidget {
  const _FeedView({
    this.onOpenMap,
    this.onOpenProfile,
    this.showBottomNav = true,
  });

  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenProfile;
  final bool showBottomNav;

  @override
  State<_FeedView> createState() => _FeedViewState();
}

class _FeedViewState extends State<_FeedView> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  bool _searching = false;
  bool _collapsed = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    // Hysteresis keeps the filter panel from flickering around one offset.
    final shouldCollapse = _collapsed
        ? position.pixels > 18
        : position.pixels > 72;
    if (shouldCollapse != _collapsed) {
      setState(() => _collapsed = shouldCollapse);
    }
    if (position.pixels < position.maxScrollExtent - 400) return;
    final vm = context.read<FeedViewModel>();
    if (vm.wantsMore) vm.loadMore();
  }

  void _onNavSelected(int index) {
    switch (index) {
      case 0:
        Navigator.of(context).popUntil((route) => route.isFirst);
      case 1:
        break;
      case 2:
        if (widget.onOpenMap != null) {
          final openMap = widget.onOpenMap!;
          Navigator.of(context).pop();
          openMap();
        } else {
          Navigator.of(context).pushReplacement(
            NsPageRoute<void>(builder: (_) => const MapScreen()),
          );
        }
      case 3:
        if (widget.onOpenProfile != null) {
          final openProfile = widget.onOpenProfile!;
          Navigator.of(context).pop();
          openProfile();
        } else {
          Navigator.of(context).pushReplacement(
            NsPageRoute<void>(builder: (_) => const CitizenProfileScreen()),
          );
        }
    }
  }

  /// The post's menu: details for everyone, plus Edit and Withdraw for your
  /// own report while the ward has not accepted it.
  Future<void> _openReportMenu(
    FeedViewModel vm,
    SubmittedReport report,
    UserProfile? liveProfile,
  ) async {
    HapticFeedback.selectionClick();
    // Re-read the report: once a ward has accepted it, the menu must not offer
    // Edit or Withdraw any more, even if the feed list is a stale copy.
    final fresh = await vm.reportService.fetchReport(report.id) ?? report;
    if (!mounted) return;
    final action = await showReportActionsSheet(
      context,
      report: fresh,
      showDetails: true,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case ReportAction.details:
        _openDetail(vm, fresh, liveProfile);
      case ReportAction.edit:
        await _editReport(vm, fresh);
      case ReportAction.withdraw:
        await _withdrawReport(vm, fresh);
      case ReportAction.share:
      case ReportAction.restore:
      case ReportAction.deleteNow:
        // Withdrawn reports are not part of the feed; restoring and deleting
        // happen in My reports. Share is not offered from the feed.
        break;
    }
  }

  Future<void> _editReport(FeedViewModel vm, SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditReportScreen(report: report)),
    );
    if (saved == true && mounted) {
      _showMessage(context.l10n.reportEditSaved);
      await vm.load();
    }
  }

  Future<void> _withdrawReport(FeedViewModel vm, SubmittedReport report) async {
    HapticFeedback.selectionClick();
    // Belt and braces: the worker refuses an accepted report too, but the
    // confirmation sheet must never even open for one.
    if (!report.canEditOrWithdraw) {
      _showMessage(context.l10n.reportLockedHint);
      return;
    }
    final choice = await showReportWithdrawSheet(context, report);
    if (choice != ReportWithdrawChoice.withdraw &&
        choice != ReportWithdrawChoice.deleteNow) {
      return;
    }
    if (!mounted) return;

    if (choice == ReportWithdrawChoice.deleteNow) {
      await _deleteReport(vm, report);
      return;
    }

    final status = await vm.withdraw(report);
    if (!mounted) return;
    _showMessage(switch (status) {
      ReportWithdrawStatus.withdrew => context.l10n.reportWithdrawn,
      ReportWithdrawStatus.locked => context.l10n.reportLockedHint,
      ReportWithdrawStatus.failed => context.l10n.reportWithdrawFailed,
    });
  }

  /// Permanently deletes the report instead of leaving it in the 10-day
  /// withdrawal period.
  Future<void> _deleteReport(FeedViewModel vm, SubmittedReport report) async {
    final status = await vm.delete(report);
    if (!mounted) return;
    _showMessage(switch (status) {
      ReportDeleteStatus.deleted => context.l10n.reportDeleted,
      ReportDeleteStatus.locked => context.l10n.reportLockedHint,
      ReportDeleteStatus.failed => context.l10n.reportDeleteFailed,
    });
  }

  void _toggleSearch() {
    HapticFeedback.selectionClick();
    final vm = context.read<FeedViewModel>();
    setState(() {
      _searching = !_searching;
      if (_searching) _collapsed = false;
    });
    if (_searching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    } else {
      _searchController.clear();
      vm.setQuery('');
      _searchFocus.unfocus();
    }
  }

  Future<void> _toggleNearMe(FeedViewModel vm) async {
    HapticFeedback.selectionClick();
    if (vm.nearMe) {
      vm.setNearMe(enabled: false);
      return;
    }
    final fix = await const LocationService().currentFix();
    if (!mounted) return;
    if (fix == null) {
      _showMessage(context.l10n.feedLocationUnavailable);
      return;
    }
    vm.setNearMe(
      enabled: true,
      latitude: fix.latitude,
      longitude: fix.longitude,
    );
  }

  void _openCategories(FeedViewModel vm) {
    HapticFeedback.selectionClick();
    final categories = CategoryService.instance.active;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => CategoryFilterSheet(
        categories: categories,
        selectedKey: vm.categoryKey,
        selectedDesk: vm.deskKey,
        onSelectedDesk: vm.setDesk,
        onSelected: (key) {
          vm.setCategory(key);
          Navigator.of(sheetContext).pop();
        },
      ),
    );
  }

  void _clearFilters(FeedViewModel vm) {
    HapticFeedback.selectionClick();
    _searchController.clear();
    vm.clearFilters();
    if (_searching) setState(() => _searching = false);
  }

  Future<void> _toggleLike(FeedViewModel vm, SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final status = await vm.toggleLike(report);
    if (!mounted) return;
    if (status == FeedActionStatus.signedOut ||
        status == FeedActionStatus.failed) {
      _showMessage(context.l10n.feedUpvoteFailed);
    }
  }

  Future<void> _toggleVote(
    FeedViewModel vm,
    SubmittedReport report,
    ReportVote vote,
  ) async {
    HapticFeedback.selectionClick();
    final status = await vm.toggleVote(report, vote);
    if (!mounted) return;
    if (status == FeedActionStatus.signedOut ||
        status == FeedActionStatus.failed) {
      _showMessage(context.l10n.feedVoteFailed);
    }
  }

  void _openComments(
    FeedViewModel vm,
    SubmittedReport report,
    UserProfile? profile,
  ) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => _CommentsSheet(
        report: report,
        isMine: vm.isMine(report),
        liveProfile: vm.isMine(report) ? profile : null,
        commentService: vm.commentService,
        reportStream: vm.reportService.watchReport(report.id),
        onCommentAdded: () => vm.refreshPreview(report.id),
      ),
    );
  }

  void _openLightbox(List<String> urls, int initialIndex) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            _FeedPhotoViewerScreen(photoUrls: urls, initialIndex: initialIndex),
      ),
    );
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openDetail(
    FeedViewModel vm,
    SubmittedReport report,
    UserProfile? liveProfile,
  ) async {
    HapticFeedback.selectionClick();
    // A ward acceptance since the last load takes Edit and Withdraw away, so
    // re-read the report before the sheet decides what to offer.
    final fresh = await vm.reportService.fetchReport(report.id) ?? report;
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => AnimatedBuilder(
        animation: vm,
        builder: (_, _) {
          final live = vm.reportById(fresh.id) ?? fresh;
          final mine = vm.isMine(live);
          return FeedDetailSheet(
            report: live,
            isMine: mine,
            liveProfile: mine ? liveProfile : null,
            busy: vm.busyReportId == live.id,
            upvoted: live.isUpvotedBy(vm.currentUserId),
            downvoted: live.isDownvotedBy(vm.currentUserId),
            onUpvote: () => _toggleLike(vm, live),
            onDownvote: () =>
                _toggleVote(vm, live, ReportVote.downvote),
            onOpenPhoto: (index) {
              Navigator.of(sheetContext).pop();
              _openLightbox(live.photoUrls, index);
            },
            onEdit: () {
              Navigator.of(sheetContext).pop();
              _editReport(vm, live);
            },
            onWithdraw: () {
              Navigator.of(sheetContext).pop();
              _withdrawReport(vm, live);
            },
            onOpenTimeline: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                NsPageRoute<void>(
                  builder: (_) => ReportTimelineScreen(
                    reportId: live.id,
                    initialTitle: live.description,
                    initialWard: live.ward == null
                        ? null
                        : 'Ward ${live.ward}',
                    initialTrackingCode: live.trackingCode,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  IssueCategory? _selectedCategory(FeedViewModel vm) {
    final key = vm.categoryKey;
    if (key == null) return null;
    return CategoryService.instance.resolve(key);
  }

  String _filterSummary(
    AppStrings strings,
    FeedViewModel vm,
    IssueCategory? category,
  ) {
    final parts = <String>[
      switch (vm.filter) {
        FeedFilter.all => strings.feedFilterAll,
        FeedFilter.kmc => Municipality.kmc.code,
        FeedFilter.lmc => Municipality.lmc.code,
      },
      if (vm.myWardOnly) strings.feedFilterMyWard,
      if (category != null) category.label(strings),
      if (vm.nearMe) strings.feedNearMe,
      if (vm.query.trim().isNotEmpty) '"${vm.query.trim()}"',
    ];
    return parts.join(' · ');
  }

  int _activeFilterCount(FeedViewModel vm) {
    var count = 0;
    if (vm.filter != FeedFilter.all) count++;
    if (vm.myWardOnly) count++;
    if (vm.deskKey != null) count++;
    if (vm.categoryKey != null) count++;
    if (vm.nearMe) count++;
    if (vm.query.trim().isNotEmpty) count++;
    return count;
  }

  String? _distanceLabel(
    FeedViewModel vm,
    SubmittedReport report,
    AppStrings strings,
  ) {
    if (!vm.nearMe) return null;
    final km = vm.distanceKmFor(report);
    return km == null ? null : strings.feedDistanceAway(km);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<FeedViewModel>();

    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, profile, _) {
        final hasHomeWard = profile?.homeWard != null;
        vm.reconcileFilter(profile);
        final filtered = vm.filteredReports(profile);
        final category = _selectedCategory(vm);
        final hasFilters = vm.hasActiveFilters;

        return Scaffold(
          bottomNavigationBar: widget.showBottomNav
              ? NsBottomNav(activeIndex: 1, onSelect: _onNavSelected)
              : null,
          body: NsBackground(
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    children: [
                      _FeedHeader(
                        resultCount: vm.loading ? null : filtered.length,
                        searchOpen: _searching,
                        filterOpen: !_collapsed,
                        activeFilters: _activeFilterCount(vm),
                        onToggleSearch: _toggleSearch,
                        onToggleFilters: () => setState(() {
                          _collapsed = !_collapsed;
                        }),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: _searching
                            ? FeedSearchField(
                                controller: _searchController,
                                focusNode: _searchFocus,
                                onChanged: vm.setQuery,
                                onClear: () {
                                  _searchController.clear();
                                  vm.setQuery('');
                                  _searchFocus.requestFocus();
                                },
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: _collapsed
                            ? FeedCollapsedFilterBar(
                                summary: _filterSummary(strings, vm, category),
                                activeCount: _activeFilterCount(vm),
                                hasFilters: hasFilters,
                                onExpand: () =>
                                    setState(() => _collapsed = false),
                                onClear: () => _clearFilters(vm),
                              )
                            : FeedFilterBar(
                                selected: vm.filter,
                                myWardOnly: vm.myWardOnly,
                                showMyWard: hasHomeWard,
                                wardNumber: profile?.homeWard,
                                nearMe: vm.nearMe,
                                savedOnly: vm.savedOnly,
                                category: category,
                                desk: vm.deskKey,
                                hasActiveFilters: hasFilters,
                                onSelect: (next) {
                                  HapticFeedback.selectionClick();
                                  vm.setFilter(next, profile: profile);
                                },
                                onToggleMyWard: () {
                                  HapticFeedback.selectionClick();
                                  vm.setMyWard(!vm.myWardOnly, profile);
                                },
                                onToggleNearMe: () => _toggleNearMe(vm),
                                onToggleSaved: () => vm.setSavedOnly(!vm.savedOnly),
                                onOpenCategories: () => _openCategories(vm),
                                onClear: () => _clearFilters(vm),
                              ),
                      ),
                      Expanded(
                        child: RefreshIndicator(
                          color: AppColors.primary,
                          onRefresh: vm.load,
                          child: ListView(
                            controller: _scrollController,
                            physics: const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            padding: const EdgeInsets.only(top: 6, bottom: 28),
                            children: [
                              if (vm.loading)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 56),
                                  child: Center(
                                    child: SizedBox(
                                      width: 28,
                                      height: 28,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.6,
                                      ),
                                    ),
                                  ),
                                )
                              else if (vm.failed && vm.reports.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    0,
                                  ),
                                  child: FeedMessageCard(
                                    icon: Icons.cloud_off_rounded,
                                    title: strings.feedLoadFailed,
                                    actionLabel: strings.retry,
                                    onAction: () => vm.load(showSpinner: true),
                                  ),
                                )
                              else if (filtered.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    0,
                                  ),
                                  child: FeedMessageCard(
                                    icon: hasFilters
                                        ? Icons.search_off_rounded
                                        : Icons.dynamic_feed_rounded,
                                    title: hasFilters
                                        ? strings.feedNoMatchesTitle
                                        : strings.feedEmptyTitle,
                                    subtitle: hasFilters
                                        ? strings.feedNoMatchesBody
                                        : strings.feedEmptyBody,
                                    actionLabel: hasFilters
                                        ? strings.feedClearFilters
                                        : null,
                                    onAction: hasFilters
                                        ? () => _clearFilters(vm)
                                        : null,
                                  ),
                                )
                              else
                                for (final report in filtered)
                                  FeedStoryCard(
                                    report: report,
                                    isMine: vm.isMine(report),
                                    liveProfile: vm.isMine(report)
                                        ? profile
                                        : null,
                                    onTap: () =>
                                        _openDetail(vm, report, profile),
                                    onMore: () =>
                                        _openReportMenu(vm, report, profile),
                                    distanceLabel: _distanceLabel(
                                      vm,
                                      report,
                                      strings,
                                    ),
                                    liked: report.isLikedBy(vm.currentUserId),
                                    likeCount: report.upvoteCount,
                                    downvoted: report.isDownvotedBy(
                                      vm.currentUserId,
                                    ),
                                    downvoteCount: report.downvoteCount,
                                    commentCount: vm
                                        .previewFor(report.id)
                                        .count,
                                    onLike: () => _toggleLike(vm, report),
                                    onDownvote: () => _toggleVote(
                                      vm,
                                      report,
                                      ReportVote.downvote,
                                    ),
                                    onComment: () =>
                                        _openComments(vm, report, profile),
                                  ),
                              if (vm.loadingMore)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 16),
                                  child: Center(
                                    child: SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.4,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Large title, one line of context, and the two round buttons that open
/// search and filters.
class _FeedHeader extends StatelessWidget {
  const _FeedHeader({
    required this.resultCount,
    required this.searchOpen,
    required this.filterOpen,
    required this.activeFilters,
    required this.onToggleSearch,
    required this.onToggleFilters,
  });

  final int? resultCount;
  final bool searchOpen;
  final bool filterOpen;
  final int activeFilters;
  final VoidCallback onToggleSearch;
  final VoidCallback onToggleFilters;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 12, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'NagarSathi',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 34,
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.1,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  resultCount == null
                      ? 'Community reports near you'
                      : '$resultCount reports near you',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _HeaderButton(
            icon: searchOpen ? Icons.search_off_rounded : Icons.search_rounded,
            tooltip: searchOpen
                ? strings.feedSearchClear
                : strings.feedSearchHint,
            active: searchOpen,
            onTap: onToggleSearch,
          ),
          const SizedBox(width: 8),
          _HeaderButton(
            icon: Icons.tune_rounded,
            tooltip: strings.feedFilters,
            active: filterOpen,
            badge: activeFilters,
            onTap: onToggleFilters,
          ),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.badge = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? tokens.surfaceSoft : tokens.surface,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: active ? tokens.accentText : tokens.heading,
                ),
                if (badge > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: tokens.primaryStrong,
                        shape: BoxShape.circle,
                        border: Border.all(color: tokens.surface, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.commentService,
    required this.onCommentAdded,
    this.reportStream,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final CommentService commentService;
  final VoidCallback onCommentAdded;
  final Stream<SubmittedReport?>? reportStream;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _sending = false;
  bool _anonymous = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    final uid = widget.commentService.currentUserId;
    if (uid == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.feedCommentFailed)));
      return;
    }
    setState(() => _sending = true);
    // Commenter is the signed-in citizen; read their profile for avatar details.
    final currentProfile = ProfileService.instance.notifier.value;
    try {
      await widget.commentService.add(
        reportId: widget.report.id,
        body: text,
        authorName: currentProfile?.displayName ?? '',
        authorUsername: currentProfile?.username,
        authorPhotoUrl: currentProfile?.photoUrl,
        authorAvatarColor: currentProfile?.avatarColor,
        isAnonymous: _anonymous,
      );
      _controller.clear();
      widget.onCommentAdded();
    } on CommentException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.feedCommentFailed)));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final uid = widget.commentService.currentUserId;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.feedComments,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.hairline),
            Expanded(
              child: StreamBuilder<SubmittedReport?>(
                stream: widget.reportStream,
                initialData: widget.report,
                builder: (context, reportSnapshot) {
                  final liveReport = reportSnapshot.data ?? widget.report;
                  final hasWardBanner = liveReport.hasWardAcknowledgement;
                  final hasSlaExtension =
                      liveReport.isSlaExtended &&
                      (liveReport.slaExtensionReason ?? '').trim().isNotEmpty;
                  final notices = liveReport.progressNotes;
                  final hasAnyOfficial =
                      hasWardBanner || hasSlaExtension || notices.isNotEmpty;

                  return StreamBuilder<List<ReportComment>>(
                    stream: widget.commentService.watch(widget.report.id),
                    builder: (context, snapshot) {
                      final comments = snapshot.data ?? const [];
                      if (!hasAnyOfficial && comments.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              strings.feedNoCommentsYet,
                              style: TextStyle(
                                color: tokens.muted,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        );
                      }

                      return ListView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        children: [
                          if (hasWardBanner) ...[
                            NsWardAcknowledgementBanner(report: liveReport),
                            const SizedBox(height: 10),
                          ],
                          if (hasSlaExtension) ...[
                            NsSlaExtensionNoticeCard(
                              reason: liveReport.slaExtensionReason!.trim(),
                              extendedUntil: liveReport.slaExtendedUntil,
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (notices.isNotEmpty) ...[
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 2,
                                left: 2,
                                bottom: 8,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.campaign_rounded,
                                    size: 15,
                                    color: tokens.skyText,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    strings.officialNoticesTitle,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.skyText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final note in notices) ...[
                              NsOfficialNoticeCard(
                                key: Key('feed-official-notice-${note.id}'),
                                note: note,
                                timeLabel: feedRelativeTime(
                                  note.createdAt,
                                  strings,
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                          if (hasAnyOfficial) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Divider(
                                      height: 1,
                                      color: tokens.hairline.withValues(
                                        alpha: 0.65,
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                    child: Text(
                                      comments.isEmpty
                                          ? strings.communityCommentsTitle
                                          : '${strings.communityCommentsTitle} (${comments.length})',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.muted,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Divider(
                                      height: 1,
                                      color: tokens.hairline.withValues(
                                        alpha: 0.65,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (comments.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 12,
                              ),
                              child: Text(
                                strings.feedNoCommentsYet,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: tokens.muted,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            )
                          else
                            for (final c in comments) ...[
                              Builder(
                                builder: (_) {
                                  final isAuthor = c.isMine(
                                    uid,
                                    ownerTag: AnonymousIdentityService
                                        .instance
                                        .cachedOwnerTag,
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        _CommentAvatar(
                                          comment: c,
                                          size: 32,
                                          isMine: isAuthor,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text.rich(
                                                TextSpan(
                                                  children: [
                                                    TextSpan(
                                                      text:
                                                          '${c.isAnonymous ? strings.feedAnonymousCitizen : c.captionName(strings.feedCitizen)}  ',
                                                      style: TextStyle(
                                                        fontSize: 13.5,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: tokens.heading,
                                                      ),
                                                    ),
                                                    TextSpan(
                                                      text: c.body,
                                                      style: TextStyle(
                                                        fontSize: 13.5,
                                                        height: 1.38,
                                                        fontWeight:
                                                            FontWeight.w500,
                                                        color: tokens.ink,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Text(
                                                feedRelativeTime(
                                                  c.createdAt,
                                                  strings,
                                                ),
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: tokens.muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (isAuthor)
                                          SizedBox(
                                            width: 44,
                                            height: 44,
                                            child: IconButton(
                                              tooltip:
                                                  strings.feedDeleteComment,
                                              onPressed: () async {
                                                final messenger =
                                                    ScaffoldMessenger.of(
                                                      context,
                                                    );
                                                try {
                                                  await widget.commentService
                                                      .delete(
                                                        widget.report.id,
                                                        c.id,
                                                        isAnonymous: c.isAnonymous,
                                                      );
                                                  widget.onCommentAdded();
                                                } on CommentException catch (
                                                  e
                                                ) {
                                                  messenger.showSnackBar(
                                                    SnackBar(
                                                      content: Text(e.message),
                                                    ),
                                                  );
                                                }
                                              },
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                size: 18,
                                                color: tokens.muted,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            Divider(height: 1, color: tokens.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.visibility_off_rounded,
                        size: 16,
                        color: tokens.muted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          strings.postAnonymously,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.ink,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        key: const Key('comment-anonymous-toggle'),
                        value: _anonymous,
                        onChanged: _sending
                            ? null
                            : (value) =>
                                  setState(() => _anonymous = value),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: tokens.surfaceSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: TextField(
                        controller: _controller,
                        maxLength: CommentService.maxLength,
                        maxLines: 3,
                        minLines: 1,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: tokens.ink,
                        ),
                        decoration: InputDecoration(
                          hintText: strings.feedCommentHint,
                          hintStyle: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: tokens.muted,
                          ),
                          counterText: '',
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: tokens.primaryStrong,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _sending ? null : _send,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: _sending
                            ? const Padding(
                                padding: EdgeInsets.all(11),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.arrow_upward_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ),
                ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CommentAvatar extends StatelessWidget {
  const _CommentAvatar({
    required this.comment,
    required this.size,
    this.isMine = false,
  });

  final ReportComment comment;
  final double size;

  /// The citizen's own comment also honours the crop saved on this device.
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    if (comment.isAnonymous) {
      return NsUserAvatar(
        profile: UserProfile(
          uid: comment.id,
          displayName: context.l10n.feedAnonymousCitizen,
        ),
        size: size,
        color: feedDeterministicColor(comment.id),
      );
    }
    final stored = _storedProfile();
    if (!isMine) return _avatar(stored);
    // The thread already carries the author's current cloud photo; a crop kept
    // on this device is only used while it still belongs to that same photo,
    // so an older crop can never win over the shared avatar.
    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, live, _) {
        final livePhoto = live?.photoUrl?.trim() ?? '';
        final localPath = live?.localPhotoPath?.trim() ?? '';
        final cloudPhoto = livePhoto.isNotEmpty
            ? livePhoto
            : (stored.photoUrl?.trim() ?? '');
        final deviceCrop = localPath.isNotEmpty && livePhoto == cloudPhoto
            ? localPath
            : null;
        final profile = stored.copyWith(
          photoUrl: cloudPhoto.isEmpty ? null : cloudPhoto,
          clearPhotoUrl: cloudPhoto.isEmpty,
          localPhotoPath: deviceCrop,
          clearLocalPhotoPath: deviceCrop == null,
        );
        return _avatar(profile);
      },
    );
  }

  /// The comment's author details, refreshed from the public profile when the
  /// thread loads, so an avatar changed later still reaches old comments.
  UserProfile _storedProfile() => UserProfile(
    uid: comment.authorId,
    displayName: comment.authorName.isNotEmpty
        ? comment.authorName
        : comment.authorId,
    username: comment.authorUsername,
    avatarColor: comment.authorAvatarColor,
    photoUrl: comment.authorPhotoUrl,
  );

  Widget _avatar(UserProfile profile) {
    final colorKey = profile.avatarColor ?? comment.authorAvatarColor;
    final avatarColor = colorKey != null
        ? CitizenAvatarColor.fromKey(colorKey)
        : feedDeterministicColor(comment.authorId);
    return NsUserAvatar(
      profile: profile,
      size: size,
      color: profile.hasCustomAvatar ? null : avatarColor,
    );
  }
}

class _FeedPhotoViewerScreen extends StatefulWidget {
  const _FeedPhotoViewerScreen({
    required this.photoUrls,
    required this.initialIndex,
  });

  final List<String> photoUrls;
  final int initialIndex;

  @override
  State<_FeedPhotoViewerScreen> createState() => _FeedPhotoViewerScreenState();
}

class _FeedPhotoViewerScreenState extends State<_FeedPhotoViewerScreen> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.photoUrls.length,
              onPageChanged: (value) => setState(() => _index = value),
              itemBuilder: (_, index) => InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Center(
                  child: Image.network(
                    widget.photoUrls[index],
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 10,
              left: 12,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.close_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
            ),
            if (widget.photoUrls.length > 1)
              Positioned(
                top: 18,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_index + 1}/${widget.photoUrls.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
