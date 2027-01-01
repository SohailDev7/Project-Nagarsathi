import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/feed_view_model.dart';
import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/municipality.dart';
import '../model/user_profile.dart';
import '../repo/category_service.dart';
import '../repo/location_service.dart';
import '../repo/profile_service.dart';
import '../repo/report_service.dart';
import '../repo/report_watch_service.dart';
import '../constants/app_theme.dart';
import '../widgets/feed_detail_sheet.dart';
import '../widgets/feed_filter_bar.dart';
import '../widgets/feed_report_sheet.dart';
import '../widgets/feed_story_card.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_shimmer.dart';
import '../widgets/report_actions_sheet.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'citizen_profile_screen.dart';
import 'edit_report_screen.dart';
import 'map_screen.dart';
import 'reopen_report_screen.dart';
import 'report_timeline_screen.dart';
import 'resolved_report_screen.dart';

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
      // Other people's reports get only View resolution and View timeline.
      showDetails: vm.isMine(fresh),
      showResolution: fresh.isResolved,
      showTimeline: true,
      // "Notify me" follows any other citizen's open report.
      showNotify: !vm.isMine(fresh) && !fresh.isCancelled,
      isWatching: ReportWatchService.instance.isWatching(fresh.id),
      isMine: vm.isMine(fresh),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case ReportAction.notifyMe:
        await _setNotify(fresh, notify: true);
      case ReportAction.stopNotify:
        await _setNotify(fresh, notify: false);
      case ReportAction.details:
        _openDetail(vm, fresh, liveProfile);
      case ReportAction.viewResolution:
        if (fresh.isResolved) {
          await Navigator.of(context).push(
            NsPageRoute<void>(
              builder: (_) => ResolvedReportScreen(
                report: fresh,
                canReopen: vm.isMine(fresh) && fresh.canReopen,
              ),
            ),
          );
          if (mounted) await vm.load();
        }
      case ReportAction.viewTimeline:
        final rawTitle = fresh.description.trim();
        final title = rawTitle.isEmpty
            ? fresh.category.label(context.l10n)
            : rawTitle;
        await Navigator.of(context).push(
          NsPageRoute<void>(
            builder: (_) => ReportTimelineScreen(
              reportId: fresh.id,
              initialTitle: title,
              initialWard: fresh.ward == null ? null : 'Ward ${fresh.ward}',
              initialTrackingCode: fresh.trackingCode,
            ),
          ),
        );
        if (mounted) await vm.load();
      case ReportAction.edit:
        await _editReport(vm, fresh);
      case ReportAction.withdraw:
        await _withdrawReport(vm, fresh);
      case ReportAction.reopen:
        await _reopenReport(vm, fresh);
      case ReportAction.share:
      case ReportAction.restore:
      case ReportAction.deleteNow:
        // Withdrawn reports are not part of the feed; restoring and deleting
        // happen in My reports. Share is not offered from the feed.
        break;
    }
  }

  /// Turns "Notify me" on or off for a report and tells the citizen.
  Future<void> _setNotify(SubmittedReport report, {required bool notify}) async {
    HapticFeedback.selectionClick();
    final status = await ReportWatchService.instance.setWatching(
      report.id,
      notify: notify,
    );
    if (!mounted) return;
    _showMessage(switch (status) {
      ReportWatchStatus.watching => context.l10n.reportNotifyEnabled,
      ReportWatchStatus.stopped => context.l10n.reportNotifyDisabled,
      ReportWatchStatus.signedOut || ReportWatchStatus.failed =>
        context.l10n.reportNotifyFailed,
    });
  }

  /// Lets the author re-open a resolved report within its window (US-41).
  Future<void> _reopenReport(
    FeedViewModel vm,
    SubmittedReport report,
  ) async {
    HapticFeedback.selectionClick();
    if (!report.canReopen) {
      _showMessage(
        report.wasReopened
            ? context.l10n.reportReopenOnceOnly
            : context.l10n.reportReopenExpired,
      );
      return;
    }
    final reopened = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ReopenReportScreen(report: report)),
    );
    if (reopened == true && mounted) {
      _showMessage(context.l10n.reportReopened);
      await vm.load();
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
    UserProfile? liveProfile, {
    bool focusComments = false,
  }) async {
    HapticFeedback.selectionClick();
    // A ward acceptance since the last load takes Edit and Withdraw away, so
    // re-read the report before the sheet decides what to offer.
    final fresh = await vm.reportService.fetchReport(report.id) ?? report;
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.34),
      elevation: 0,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: DraggableScrollableSheet(
          initialChildSize: focusComments ? 0.94 : 0.62,
          minChildSize: 0.45,
          maxChildSize: 0.94,
          expand: false,
          snap: true,
          snapSizes: const [0.62],
          builder: (sheetContext, scrollController) => AnimatedBuilder(
            animation: vm,
            builder: (_, _) {
              final live = vm.reportById(fresh.id) ?? fresh;
              final mine = vm.isMine(live);
              return FeedReportSheet(
                report: live,
                isMine: mine,
                liveProfile: mine ? liveProfile : null,
                busy: vm.busyReportId == live.id,
                scrollController: scrollController,
                upvoted: live.isUpvotedBy(vm.currentUserId),
                downvoted: live.isDownvotedBy(vm.currentUserId),
                commentService: vm.commentService,
                onCommentAdded: () => vm.refreshPreview(live.id),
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
                onReopen: () {
                  Navigator.of(sheetContext).pop();
                  _reopenReport(vm, live);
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
                onViewResolution: () {
                  Navigator.of(sheetContext).pop();
                  Navigator.of(context)
                      .push(
                        NsPageRoute<void>(
                          builder: (_) => ResolvedReportScreen(
                            report: live,
                            canReopen: mine && live.canReopen,
                          ),
                        ),
                      )
                      .then((_) => vm.load());
                },
              );
            },
          ),
        ),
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
                                const _FeedSkeleton()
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
                                    onComment: () => _openDetail(
                                      vm,
                                      report,
                                      profile,
                                      focusComments: true,
                                    ),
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

/// Shimmer cards that match a feed post while the first page loads.
class _FeedSkeleton extends StatelessWidget {
  const _FeedSkeleton();

  @override
  Widget build(BuildContext context) {
    return NsShimmer(
      key: const Key('feed-loading'),
      child: Column(
        children: [
          for (var index = 0; index < 3; index++) const _FeedCardSkeleton(),
        ],
      ),
    );
  }
}

class _FeedCardSkeleton extends StatelessWidget {
  const _FeedCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: NsSkeletonCard(
        radius: 18,
        padding: EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NsSkeletonBox(width: 30, height: 58, radius: 15),
            SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      NsSkeletonBox(width: 28, height: 28, circle: true),
                      SizedBox(width: 8),
                      Expanded(
                        child: NsSkeletonLine(widthFactor: 0.5, height: 10),
                      ),
                    ],
                  ),
                  SizedBox(height: 10),
                  NsSkeletonLine(widthFactor: 0.92),
                  SizedBox(height: 7),
                  NsSkeletonLine(widthFactor: 0.68),
                  SizedBox(height: 10),
                  NsSkeletonBox(height: 150, radius: 14),
                  SizedBox(height: 10),
                  Row(
                    children: [
                      NsSkeletonBox(width: 56, height: 18, radius: 9),
                      Spacer(),
                      NsSkeletonBox(width: 34, height: 18, radius: 9),
                      SizedBox(width: 8),
                      NsSkeletonBox(width: 34, height: 18, radius: 9),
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
      padding: const EdgeInsets.fromLTRB(20, 6, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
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
        color: active ? tokens.mint : tokens.surface,
        shape: CircleBorder(
          side: BorderSide(
            color: active
                ? tokens.accentText.withValues(alpha: 0.28)
                : tokens.border,
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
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
                    top: 9,
                    right: 9,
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
