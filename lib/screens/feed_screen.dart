import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../features/feed/view_models/feed_view_model.dart';
import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../models/municipality.dart';
import '../models/report_comment.dart';
import '../models/user_profile.dart';
import '../services/category_service.dart';
import '../services/comment_service.dart';
import '../services/location_service.dart';
import '../services/profile_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_bottom_nav.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_user_avatar.dart';
import '../widgets/report_actions_sheet.dart';
import '../widgets/report_withdraw_sheet.dart';
import 'citizen_profile_screen.dart';
import 'edit_report_screen.dart';
import 'map_screen.dart';

/// Instagram-style community feed showing civic reports filed by all users.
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
        // Withdrawn reports are not part of the feed; restoring happens in
        // My reports. Share is not offered from the feed.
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
    final confirmed = await showReportWithdrawSheet(context, report);
    if (confirmed != true || !mounted) return;

    final status = await vm.withdraw(report);
    if (!mounted) return;
    _showMessage(switch (status) {
      ReportWithdrawStatus.withdrew => context.l10n.reportWithdrawn,
      ReportWithdrawStatus.locked => context.l10n.reportLockedHint,
      ReportWithdrawStatus.failed => context.l10n.reportWithdrawFailed,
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => _CategoryFilterSheet(
        categories: categories,
        selectedKey: vm.categoryKey,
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
    if (status == FeedActionStatus.signedOut) {
      _showMessage(context.l10n.feedCommentFailed);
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
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => _CommentsSheet(
        report: report,
        isMine: vm.isMine(report),
        liveProfile: vm.isMine(report) ? profile : null,
        commentService: vm.commentService,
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
    final mine = vm.isMine(fresh);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => _FeedDetailSheet(
        report: fresh,
        isMine: mine,
        liveProfile: mine ? liveProfile : null,
        busy: vm.busyReportId == fresh.id,
        onOpenPhoto: (index) {
          Navigator.of(sheetContext).pop();
          _openLightbox(fresh.photoUrls, index);
        },
        onEdit: () {
          Navigator.of(sheetContext).pop();
          _editReport(vm, fresh);
        },
        onWithdraw: () {
          Navigator.of(sheetContext).pop();
          _withdrawReport(vm, fresh);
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
            ambientGlow: true,
            child: SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    children: [
                      _FeedUtilityBar(
                        resultCount: vm.loading ? null : filtered.length,
                        searchOpen: _searching,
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
                            ? _FeedSearchField(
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
                            ? _CollapsedFilterBar(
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
                                category: category,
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
                            padding: const EdgeInsets.only(top: 4, bottom: 28),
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
                                  padding: const EdgeInsets.all(16),
                                  child: _FeedMessageCard(
                                    icon: Icons.cloud_off_rounded,
                                    title: strings.feedLoadFailed,
                                    actionLabel: strings.retry,
                                    onAction: () => vm.load(showSpinner: true),
                                  ),
                                )
                              else if (filtered.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: _FeedMessageCard(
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
                                  _InstagramPostCard(
                                    report: report,
                                    isMine: vm.isMine(report),
                                    liveProfile: vm.isMine(report)
                                        ? profile
                                        : null,
                                    onTap: () =>
                                        _openDetail(vm, report, profile),
                                    onOpenPhoto: (index) =>
                                        _openLightbox(report.photoUrls, index),
                                    onMore: () =>
                                        _openReportMenu(vm, report, profile),
                                    distanceLabel: _distanceLabel(
                                      vm,
                                      report,
                                      strings,
                                    ),
                                    liked: report.isLikedBy(vm.currentUserId),
                                    likeCount: report.likeCount,
                                    commentCount: vm
                                        .previewFor(report.id)
                                        .count,
                                    commentPreview: vm.previewFor(report.id),
                                    onLike: () => _toggleLike(vm, report),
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

class FeedFilterBar extends StatelessWidget {
  const FeedFilterBar({
    super.key,
    required this.selected,
    required this.myWardOnly,
    required this.showMyWard,
    required this.wardNumber,
    required this.nearMe,
    required this.category,
    required this.hasActiveFilters,
    required this.onSelect,
    required this.onToggleMyWard,
    required this.onToggleNearMe,
    required this.onOpenCategories,
    required this.onClear,
  });

  final FeedFilter selected;
  final bool myWardOnly;
  final bool showMyWard;
  final int? wardNumber;
  final bool nearMe;
  final IssueCategory? category;
  final bool hasActiveFilters;
  final ValueChanged<FeedFilter> onSelect;
  final VoidCallback onToggleMyWard;
  final VoidCallback onToggleNearMe;
  final VoidCallback onOpenCategories;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final wardLabel = wardNumber == null
        ? strings.feedFilterMyWard
        : '${strings.feedFilterMyWard} $wardNumber';

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        decoration: BoxDecoration(
          color: tokens.surface.withValues(alpha: isDark ? 0.82 : 0.9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: tokens.hairline),
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: tokens.shadow.withValues(alpha: 0.16),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _AreaSegmentedControl(
                    selected: selected,
                    onSelected: onSelect,
                  ),
                ),
                if (hasActiveFilters) ...[
                  const SizedBox(width: 8),
                  _ClearFilterButton(onTap: onClear),
                ],
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  if (showMyWard) ...[
                    _FilterPill(
                      icon: Icons.home_rounded,
                      label: wardLabel,
                      active: myWardOnly,
                      onTap: onToggleMyWard,
                    ),
                    const SizedBox(width: 8),
                  ],
                  _FilterPill(
                    icon: Icons.near_me_rounded,
                    label: strings.feedNearMe,
                    active: nearMe,
                    onTap: onToggleNearMe,
                  ),
                  const SizedBox(width: 8),
                  _FilterPill(
                    icon: category?.icon ?? Icons.grid_view_rounded,
                    label:
                        category?.label(strings) ?? strings.feedCategoryFilter,
                    active: category != null,
                    trailing: Icons.expand_more_rounded,
                    onTap: onOpenCategories,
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

/// Three-way area switch with a sliding active pill.
class _AreaSegmentedControl extends StatelessWidget {
  const _AreaSegmentedControl({
    required this.selected,
    required this.onSelected,
  });

  final FeedFilter selected;
  final ValueChanged<FeedFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final options = <(FeedFilter, String, IconData?)>[
      (FeedFilter.all, strings.feedFilterAll, Icons.public_rounded),
      (FeedFilter.kmc, Municipality.kmc.code, null),
      (FeedFilter.lmc, Municipality.lmc.code, null),
    ];
    final found = options.indexWhere((option) => option.$1 == selected);
    final index = found < 0 ? 0 : found;
    final baseStyle = DefaultTextStyle.of(context).style;

    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: tabWidth * index,
                top: 0,
                bottom: 0,
                width: tabWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: tokens.border.withValues(alpha: 0.75),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 7,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < options.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        label: options[i].$2,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(13),
                          splashFactory: NoSplash.splashFactory,
                          highlightColor: Colors.transparent,
                          onTap: () => onSelected(options[i].$1),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (options[i].$3 != null) ...[
                                  Icon(
                                    options[i].$3,
                                    size: 14,
                                    color: i == index
                                        ? tokens.heading
                                        : tokens.muted,
                                  ),
                                  const SizedBox(width: 5),
                                ],
                                AnimatedDefaultTextStyle(
                                  duration: const Duration(milliseconds: 180),
                                  style: baseStyle.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: i == index
                                        ? FontWeight.w900
                                        : FontWeight.w700,
                                    color: i == index
                                        ? tokens.heading
                                        : tokens.muted,
                                    letterSpacing: 0.1,
                                  ),
                                  child: Text(options[i].$2),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Rounded toggle used for My ward, Near me, Category and Clear.
class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.onTap,
    this.icon,
    this.trailing,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? trailing;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = NsColors.of(context);
    final accent = active ? tokens.accentText : tokens.muted;

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 34),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: active
                  ? AppColors.primary.withValues(alpha: 0.14)
                  : tokens.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active
                    ? scheme.primary.withValues(alpha: 0.55)
                    : tokens.border,
                width: 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14, color: accent),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                    color: active ? tokens.accentText : tokens.heading,
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 2),
                  Icon(trailing, size: 15, color: accent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Always-visible reset that never scrolls out of reach with the chips.
class _ClearFilterButton extends StatelessWidget {
  const _ClearFilterButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    return Tooltip(
      message: strings.feedClearFilters,
      child: Material(
        color: tokens.mint,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            width: 38,
            height: 38,
            child: Icon(
              Icons.filter_alt_off_rounded,
              size: 18,
              color: tokens.accentText,
            ),
          ),
        ),
      ),
    );
  }
}

/// The filter strip after it collapses while the citizen scrolls.
class _CollapsedFilterBar extends StatelessWidget {
  const _CollapsedFilterBar({
    required this.summary,
    required this.activeCount,
    required this.hasFilters,
    required this.onExpand,
    required this.onClear,
  });

  final String summary;
  final int activeCount;
  final bool hasFilters;
  final VoidCallback onExpand;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tokens.hairline),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onExpand,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18, color: tokens.accentText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                  if (activeCount > 0) ...[
                    NsChip(
                      label: '$activeCount',
                      compact: true,
                      tone: NsChipTone.green,
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (hasFilters)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: strings.feedClearFilters,
                      onPressed: onClear,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: tokens.muted,
                      ),
                    ),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 20,
                    color: tokens.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Slim brand row: no feed title, just identity, count, search and filters.
class _FeedUtilityBar extends StatelessWidget {
  const _FeedUtilityBar({
    required this.resultCount,
    required this.searchOpen,
    required this.onToggleSearch,
    required this.onToggleFilters,
  });

  final int? resultCount;
  final bool searchOpen;
  final VoidCallback onToggleSearch;
  final VoidCallback onToggleFilters;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 5, 10, 7),
      child: Row(
        children: [
          const NsLogo(size: 28, depth: 0),
          const SizedBox(width: 9),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    'NagarSathi',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      color: tokens.heading,
                    ),
                  ),
                ),
                if (resultCount != null) ...[
                  const SizedBox(width: 8),
                  NsChip(
                    label: '$resultCount',
                    compact: true,
                    tone: NsChipTone.green,
                  ),
                ],
              ],
            ),
          ),
          _UtilityIconButton(
            icon: searchOpen ? Icons.search_off_rounded : Icons.search_rounded,
            tooltip: searchOpen
                ? strings.feedSearchClear
                : strings.feedSearchHint,
            active: searchOpen,
            onTap: onToggleSearch,
          ),
          const SizedBox(width: 2),
          _UtilityIconButton(
            icon: Icons.tune_rounded,
            tooltip: strings.feedFilters,
            onTap: onToggleFilters,
          ),
        ],
      ),
    );
  }
}

class _UtilityIconButton extends StatelessWidget {
  const _UtilityIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: active ? tokens.mint : tokens.surface.withValues(alpha: 0.72),
          shape: BoxShape.circle,
          border: Border.all(color: tokens.hairline),
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Icon(
              icon,
              size: 19,
              color: active ? tokens.accentText : tokens.heading,
            ),
          ),
        ),
      ),
    );
  }
}

class _FeedSearchField extends StatelessWidget {
  const _FeedSearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.surfaceSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: tokens.border),
        ),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: tokens.ink,
          ),
          decoration: InputDecoration(
            hintText: strings.feedSearchHint,
            hintStyle: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 19,
              color: tokens.muted,
            ),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: strings.feedSearchClear,
                    onPressed: onClear,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: tokens.muted,
                    ),
                  ),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: InputBorder.none,
          ),
        ),
      ),
    );
  }
}

class _CategoryFilterSheet extends StatelessWidget {
  const _CategoryFilterSheet({
    required this.categories,
    required this.selectedKey,
    required this.onSelected,
  });

  final List<IssueCategory> categories;
  final String? selectedKey;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.62,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.feedCategoryFilter,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FilterPill(
                    icon: Icons.grid_view_rounded,
                    label: strings.feedAllCategories,
                    active: selectedKey == null,
                    onTap: () => onSelected(null),
                  ),
                  for (final category in categories)
                    _FilterPill(
                      icon: category.icon,
                      label: category.label(strings),
                      active: category.key == selectedKey,
                      onTap: () => onSelected(category.key),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AuthorResolved {
  const _AuthorResolved({
    required this.displayName,
    required this.handle,
    required this.captionName,
    required this.avatarProfile,
    required this.avatarColor,
  });

  final String displayName;
  final String? handle;
  final String captionName;
  final UserProfile avatarProfile;
  final CitizenAvatarColor avatarColor;
}

_AuthorResolved _resolveAuthor(
  SubmittedReport report,
  bool isMine,
  UserProfile? liveProfile,
  AppStrings strings,
) {
  final name =
      (isMine &&
              liveProfile != null &&
              liveProfile.displayName.trim().isNotEmpty
          ? liveProfile.displayName.trim()
          : report.authorName?.trim()) ??
      '';
  final usernameRaw =
      (isMine &&
              liveProfile?.username != null &&
              liveProfile!.username!.trim().isNotEmpty
          ? liveProfile.username!.trim()
          : report.authorUsername?.trim()) ??
      '';
  final handle = usernameRaw.isEmpty
      ? null
      : (usernameRaw.startsWith('@') ? usernameRaw : '@$usernameRaw');

  final displayName = name.isNotEmpty
      ? name
      : (handle ?? (isMine ? strings.feedYou : strings.feedCitizen));
  final captionName = handle ?? displayName;

  final colorKey = isMine && liveProfile?.avatarColor != null
      ? liveProfile!.avatarColor
      : report.authorAvatarColor;
  final avatarColor = colorKey != null
      ? CitizenAvatarColor.fromKey(colorKey)
      : _deterministicColor(report.reporterId ?? report.id);

  final photoUrl = isMine && liveProfile != null
      ? liveProfile.photoUrl
      : report.authorPhotoUrl;
  final localPhotoPath = isMine && liveProfile != null
      ? liveProfile.localPhotoPath
      : null;

  final avatarProfile = UserProfile(
    uid: report.reporterId ?? report.id,
    displayName: name.isNotEmpty ? name : displayName,
    username: usernameRaw.isEmpty ? null : usernameRaw,
    photoUrl: photoUrl,
    localPhotoPath: localPhotoPath,
  );

  return _AuthorResolved(
    displayName: displayName,
    handle: handle,
    captionName: captionName,
    avatarProfile: avatarProfile,
    avatarColor: avatarColor,
  );
}

CitizenAvatarColor _deterministicColor(String seed) {
  var hash = 0;
  for (final code in seed.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  return CitizenAvatarColor.values[hash % CitizenAvatarColor.values.length];
}

class _AuthorAvatarRing extends StatelessWidget {
  const _AuthorAvatarRing({required this.author, this.size = 38});

  final _AuthorResolved author;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primary, AppColors.sun],
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: tokens.surface,
          shape: BoxShape.circle,
        ),
        child: NsUserAvatar(
          profile: author.avatarProfile,
          size: size,
          color: author.avatarProfile.hasCustomAvatar
              ? null
              : author.avatarColor,
        ),
      ),
    );
  }
}

/// Adaptive photo carousel that preserves each photo's natural aspect ratio
/// (from 9:16 portrait through 16:9 landscape) without cropping.
class _FeedMediaCarousel extends StatefulWidget {
  const _FeedMediaCarousel({
    required this.photoUrls,
    required this.fallbackIcon,
    required this.onTapPhoto,
    this.onDoubleTap,
  });

  final List<String> photoUrls;
  final IconData fallbackIcon;
  final ValueChanged<int> onTapPhoto;
  final VoidCallback? onDoubleTap;

  @override
  State<_FeedMediaCarousel> createState() => _FeedMediaCarouselState();
}

class _FeedMediaCarouselState extends State<_FeedMediaCarousel> {
  static final Map<String, double> _ratioCache = {};
  static const double _minRatio = 4 / 5;
  static const double _maxRatio = 16 / 9;

  int _photoIndex = 0;
  final List<(ImageStream, ImageStreamListener)> _subscriptions = [];

  @override
  void initState() {
    super.initState();
    _resolveRatios();
  }

  @override
  void didUpdateWidget(covariant _FeedMediaCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrls != widget.photoUrls) {
      _clearSubscriptions();
      _photoIndex = 0;
      _resolveRatios();
    }
  }

  @override
  void dispose() {
    _clearSubscriptions();
    super.dispose();
  }

  void _clearSubscriptions() {
    for (final (stream, listener) in _subscriptions) {
      // A failed load can dispose the stream before the widget unmounts.
      try {
        stream.removeListener(listener);
      } catch (_) {
        // Nothing to detach from a stream that is already gone.
      }
    }
    _subscriptions.clear();
  }

  void _resolveRatios() {
    for (final url in widget.photoUrls) {
      if (_ratioCache.containsKey(url) || url.trim().isEmpty) continue;
      final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener((info, _) {
        final width = info.image.width.toDouble();
        final height = info.image.height.toDouble();
        if (width > 0 && height > 0) {
          _ratioCache[url] = (width / height).clamp(_minRatio, _maxRatio);
          if (mounted) setState(() {});
        }
        stream.removeListener(listener);
      }, onError: (_, _) => stream.removeListener(listener));
      stream.addListener(listener);
      _subscriptions.add((stream, listener));
    }
  }

  double get _activeAspectRatio {
    if (widget.photoUrls.isEmpty) return 4 / 3;
    final currentUrl =
        widget.photoUrls[_photoIndex.clamp(0, widget.photoUrls.length - 1)];
    return _ratioCache[currentUrl] ?? 4 / 3;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backdrop = isDark ? tokens.background : tokens.surfaceSoft;

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: AspectRatio(
          aspectRatio: _activeAspectRatio,
          child: ColoredBox(
            color: backdrop,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  itemCount: widget.photoUrls.length,
                  onPageChanged: (index) => setState(() => _photoIndex = index),
                  itemBuilder: (_, index) => GestureDetector(
                    onTap: () => widget.onTapPhoto(index),
                    onDoubleTap: widget.onDoubleTap,
                    child: Image.network(
                      widget.photoUrls[index],
                      fit: BoxFit.contain,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Center(
                          child: SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              value: progress.expectedTotalBytes != null
                                  ? progress.cumulativeBytesLoaded /
                                        progress.expectedTotalBytes!
                                  : null,
                            ),
                          ),
                        );
                      },
                      errorBuilder: (_, _, _) => Center(
                        child: Icon(
                          widget.fallbackIcon,
                          size: 40,
                          color: tokens.muted,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.photoUrls.length > 1)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.68),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_photoIndex + 1}/${widget.photoUrls.length}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                if (widget.photoUrls.length > 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < widget.photoUrls.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: i == _photoIndex ? 7.5 : 5.5,
                            height: i == _photoIndex ? 7.5 : 5.5,
                            margin: const EdgeInsets.symmetric(horizontal: 2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == _photoIndex
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: 0.48),
                            ),
                          ),
                      ],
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

class _InstagramPostCard extends StatefulWidget {
  const _InstagramPostCard({
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.onTap,
    required this.onOpenPhoto,
    required this.onMore,
    required this.liked,
    required this.likeCount,
    required this.commentCount,
    required this.commentPreview,
    required this.onLike,
    required this.onComment,
    this.distanceLabel,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final VoidCallback onTap;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onMore;
  final bool liked;
  final int likeCount;
  final int commentCount;
  final CommentPreview commentPreview;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final String? distanceLabel;

  @override
  State<_InstagramPostCard> createState() => _InstagramPostCardState();
}

class _InstagramPostCardState extends State<_InstagramPostCard> {
  bool _expanded = false;
  bool _bursting = false;
  int _burstKey = 0;

  /// Instagram's gesture: a double tap likes the post (never unlikes it) and
  /// answers with a heart over the photo.
  void _handleDoubleTap() {
    HapticFeedback.mediumImpact();
    if (!widget.liked) widget.onLike();
    setState(() {
      _bursting = true;
      _burstKey++;
    });
  }

  void _handleBurstEnd() {
    if (mounted && _bursting) setState(() => _bursting = false);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final report = widget.report;
    final author = _resolveAuthor(
      report,
      widget.isMine,
      widget.liveProfile,
      strings,
    );
    final (statusLabel, statusTone) = _reportStatusStyle(
      report.status,
      strings,
    );
    final place = report.locationLabel ?? report.coordinates;
    final showMenu = widget.isMine && report.canEditOrWithdraw;
    final radius = BorderRadius.circular(22);

    final media = report.photoUrls.isNotEmpty
        ? Stack(
            children: [
              _FeedMediaCarousel(
                photoUrls: report.photoUrls,
                fallbackIcon: report.category.icon,
                onTapPhoto: widget.onOpenPhoto,
                onDoubleTap: _handleDoubleTap,
              ),
              Positioned(
                left: 10,
                bottom: 10,
                child: _MediaChip(
                  icon: report.category.icon,
                  label: report.category.label(strings),
                ),
              ),
            ],
          )
        : _CategoryHero(report: report, onTap: widget.onTap);

    return Padding(
      key: Key('feed-report-${report.id}'),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: isDark
              ? null
              : [
                  BoxShadow(
                    color: tokens.shadow.withValues(alpha: 0.22),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            color: tokens.surface,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Condensed author row: avatar + name + status, place/time below.
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _AuthorAvatarRing(author: author, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    author.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -0.2,
                                      color: tokens.heading,
                                    ),
                                  ),
                                ),
                                if (author.handle != null &&
                                    author.handle != author.displayName) ...[
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      author.handle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.muted,
                                      ),
                                    ),
                                  ),
                                ],
                                if (widget.isMine) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: tokens.mint,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      strings.feedYou,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.accentText,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                if (place.isNotEmpty) ...[
                                  Icon(
                                    Icons.place_outlined,
                                    size: 11.5,
                                    color: tokens.accentText,
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      place,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: tokens.muted,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '  ·  ',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ],
                                if (widget.distanceLabel != null) ...[
                                  Text(
                                    widget.distanceLabel!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.accentText,
                                    ),
                                  ),
                                  Text(
                                    '  ·  ',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ],
                                Text(
                                  _relativeTime(
                                    report.createdAt,
                                    strings,
                                  ).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 0.3,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.muted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      NsChip(
                        label: statusLabel,
                        tone: statusTone,
                        compact: true,
                      ),
                      if (showMenu)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: strings.feedFilters,
                          onPressed: widget.onMore,
                          icon: Icon(
                            Icons.more_horiz_rounded,
                            size: 20,
                            color: tokens.muted,
                          ),
                        )
                      else
                        const SizedBox(width: 6),
                    ],
                  ),
                ),

                // Inset media card with the category floating over the photo. A
                // double tap anywhere on it likes the report, like Instagram.
                Padding(
                  key: Key('feed-media-${report.id}'),
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        media,
                        if (_bursting)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: Center(
                                child: _HeartBurst(
                                  key: ValueKey(_burstKey),
                                  onEnd: _handleBurstEnd,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // Icon actions with counts. Share was removed from the product.
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
                  child: Row(
                    children: [
                      _PostAction(
                        icon: widget.liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: widget.liked ? const Color(0xFFE53935) : null,
                        count: widget.likeCount,
                        tooltip: widget.liked
                            ? strings.feedUnlike
                            : strings.feedLike,
                        scaleWhenActive: widget.liked,
                        onTap: widget.onLike,
                      ),
                      _PostAction(
                        icon: Icons.chat_bubble_outline_rounded,
                        count: widget.commentCount,
                        tooltip: strings.feedComments,
                        onTap: widget.onComment,
                      ),
                    ],
                  ),
                ),

                // Inline caption + two most recent comments.
                GestureDetector(
                  onTap: () {
                    if (report.description.length > 110) {
                      setState(() => _expanded = !_expanded);
                    } else {
                      widget.onTap();
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${author.captionName}  ',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                  color: tokens.heading,
                                ),
                              ),
                              TextSpan(
                                text: report.description,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.42,
                                  fontWeight: FontWeight.w500,
                                  color: tokens.ink,
                                ),
                              ),
                            ],
                          ),
                          maxLines: _expanded ? null : 3,
                          overflow: _expanded ? null : TextOverflow.ellipsis,
                        ),
                        if (widget.commentPreview.latest.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          for (final c in widget.commentPreview.latest.take(2))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text:
                                          '${c.captionName(strings.feedCitizen)}  ',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.heading,
                                      ),
                                    ),
                                    TextSpan(
                                      text: c.body,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.35,
                                        fontWeight: FontWeight.w500,
                                        color: tokens.ink,
                                      ),
                                    ),
                                  ],
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        if (widget.commentCount >
                            widget.commentPreview.latest.length)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: GestureDetector(
                              onTap: widget.onComment,
                              child: Text(
                                strings.feedViewAllComments(
                                  widget.commentCount,
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.muted,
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
    );
  }
}

/// A white heart that pops over the media on a double tap, then fades away.
class _HeartBurst extends StatefulWidget {
  const _HeartBurst({super.key, required this.onEnd});

  final VoidCallback onEnd;

  @override
  State<_HeartBurst> createState() => _HeartBurstState();
}

class _HeartBurstState extends State<_HeartBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 720),
  );

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onEnd();
    });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final scale =
            0.5 + 0.7 * Curves.elasticOut.transform((t / 0.55).clamp(0.0, 1.0));
        final opacity = t < 0.68 ? 1.0 : ((1 - t) / 0.32).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: const Icon(
              Icons.favorite_rounded,
              size: 96,
              color: Colors.white,
              shadows: [
                Shadow(
                  color: Color(0x66000000),
                  blurRadius: 24,
                  offset: Offset(0, 6),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MediaChip extends StatelessWidget {
  const _MediaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: Colors.white),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryHero extends StatelessWidget {
  const _CategoryHero({required this.report, required this.onTap});

  final SubmittedReport report;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 132,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.surfaceSoft, tokens.mint],
          ),
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: tokens.border),
                ),
                child: Icon(
                  report.category.icon,
                  size: 24,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                report.category.label(strings),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PostAction extends StatelessWidget {
  const _PostAction({
    required this.icon,
    required this.count,
    required this.tooltip,
    required this.onTap,
    this.color,
    this.scaleWhenActive = false,
  });

  final IconData icon;
  final int count;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;
  final bool scaleWhenActive;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: scaleWhenActive ? 1.12 : 1.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutBack,
                  child: Icon(icon, size: 21, color: color ?? tokens.heading),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 5),
                  Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: tokens.heading,
                    ),
                  ),
                ],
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
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final CommentService commentService;
  final VoidCallback onCommentAdded;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _sending = false;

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
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                strings.feedComments,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: StreamBuilder<List<ReportComment>>(
                stream: widget.commentService.watch(widget.report.id),
                builder: (context, snapshot) {
                  final comments = snapshot.data ?? const [];
                  if (comments.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          strings.feedNoCommentsYet,
                          style: TextStyle(
                            color: tokens.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    itemCount: comments.length,
                    itemBuilder: (_, index) {
                      final c = comments[index];
                      final isAuthor = c.isMine(uid);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _CommentAvatar(
                              comment: c,
                              size: 32,
                              isMine: isAuthor,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text.rich(
                                    TextSpan(
                                      children: [
                                        TextSpan(
                                          text:
                                              '${c.captionName(strings.feedCitizen)}  ',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w900,
                                            color: tokens.heading,
                                          ),
                                        ),
                                        TextSpan(
                                          text: c.body,
                                          style: TextStyle(
                                            fontSize: 13,
                                            height: 1.35,
                                            fontWeight: FontWeight.w500,
                                            color: tokens.ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _relativeTime(c.createdAt, strings),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isAuthor)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: strings.feedDeleteComment,
                                onPressed: () async {
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  try {
                                    await widget.commentService.delete(
                                      widget.report.id,
                                      c.id,
                                    );
                                    widget.onCommentAdded();
                                  } on CommentException catch (e) {
                                    messenger.showSnackBar(
                                      SnackBar(content: Text(e.message)),
                                    );
                                  }
                                },
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                  color: tokens.muted,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      maxLength: CommentService.maxLength,
                      maxLines: 3,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: strings.feedCommentHint,
                        counterText: '',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(20),
                          borderSide: BorderSide(color: tokens.border),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(Icons.send_rounded, color: AppColors.primary),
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
        : _deterministicColor(comment.authorId);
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
                      fontWeight: FontWeight.w800,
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

class _FeedDetailSheet extends StatelessWidget {
  const _FeedDetailSheet({
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.busy,
    required this.onOpenPhoto,
    required this.onEdit,
    required this.onWithdraw,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final bool busy;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final author = _resolveAuthor(report, isMine, liveProfile, strings);
    final (statusLabel, statusTone) = _reportStatusStyle(
      report.status,
      strings,
    );
    final place = report.locationLabel ?? report.coordinates;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _AuthorAvatarRing(author: author, size: 42),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        author.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                        ),
                      ),
                      Text(
                        [
                          if (author.handle != null &&
                              author.handle != author.displayName)
                            author.handle!,
                          _relativeTime(report.createdAt, strings),
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                NsChip(label: statusLabel, tone: statusTone, compact: true),
              ],
            ),
            if (report.photoUrls.isNotEmpty) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: _FeedMediaCarousel(
                  photoUrls: report.photoUrls,
                  fallbackIcon: report.category.icon,
                  onTapPhoto: onOpenPhoto,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(report.category.icon, size: 16, color: tokens.accentText),
                const SizedBox(width: 6),
                Text(
                  report.category.label(strings),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              report.description,
              style: TextStyle(
                fontSize: 14,
                height: 1.48,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            if (place.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    Icons.place_outlined,
                    size: 16,
                    color: tokens.accentText,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      place,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (isMine && report.canEditOrWithdraw) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: NsOutlineButton(
                      label: strings.reportEdit,
                      icon: Icons.edit_outlined,
                      height: 44,
                      onPressed: busy ? null : onEdit,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: NsOutlineButton(
                      label: strings.reportWithdraw,
                      icon: Icons.delete_outline_rounded,
                      height: 44,
                      tone: NsOutlineTone.danger,
                      onPressed: busy ? null : onWithdraw,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FeedMessageCard extends StatelessWidget {
  const _FeedMessageCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border, width: 1.2),
      ),
      child: Column(
        children: [
          Icon(icon, size: 34, color: tokens.muted),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            NsOutlineButton(
              label: actionLabel!,
              height: 40,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

(String, NsChipTone) _reportStatusStyle(String status, AppStrings strings) {
  return switch (status) {
    SubmittedReport.statusPending => (
      strings.reportStatusPending,
      NsChipTone.muted,
    ),
    SubmittedReport.statusUnderReview => (
      strings.reportStatusUnderReview,
      NsChipTone.sky,
    ),
    SubmittedReport.statusAssigned => (
      strings.reportStatusAssigned,
      NsChipTone.sky,
    ),
    SubmittedReport.statusResolved => (
      strings.reportStatusResolved,
      NsChipTone.green,
    ),
    SubmittedReport.statusCancelled => (
      strings.reportStatusCancelled,
      NsChipTone.muted,
    ),
    _ => (strings.reportStatusSubmitted, NsChipTone.sun),
  };
}

String _relativeTime(DateTime createdAt, AppStrings strings) {
  final diff = DateTime.now().difference(createdAt.toLocal());
  if (diff.inMinutes < 1) return strings.feedJustNow;
  if (diff.inMinutes < 60) return strings.feedMinutesAgo(diff.inMinutes);
  if (diff.inHours < 24) return strings.feedHoursAgo(diff.inHours);
  if (diff.inDays < 7) return strings.feedDaysAgo(diff.inDays);
  final local = createdAt.toLocal();
  return '${local.day}/${local.month}/${local.year}';
}
