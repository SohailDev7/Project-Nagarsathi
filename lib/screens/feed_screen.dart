import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../l10n/app_strings.dart';
import '../models/citizen_avatar.dart';
import '../models/civic_report.dart';
import '../models/report_comment.dart';
import '../models/municipality.dart';
import '../models/user_profile.dart';
import '../services/category_service.dart';
import '../services/comment_service.dart';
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
import '../widgets/report_withdraw_sheet.dart';
import 'citizen_profile_screen.dart';
import 'edit_report_screen.dart';
import 'map_screen.dart';

enum _FeedFilter { all, myWard, kmc, lmc }

/// Instagram-style community feed showing civic reports filed by all users.
class FeedScreen extends StatefulWidget {
  const FeedScreen({
    super.key,
    this.reportService,
    this.onOpenMap,
    this.onOpenProfile,
  });

  /// Overridable for widget tests.
  final ReportService? reportService;

  /// Optional navigation callbacks provided when opened from Home.
  final VoidCallback? onOpenMap;
  final VoidCallback? onOpenProfile;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  late final ReportService _service =
      widget.reportService ?? ReportService.instance;

  List<SubmittedReport> _reports = const [];
  bool _loading = true;
  bool _failed = false;
  _FeedFilter _filter = _FeedFilter.all;
  String? _busyReportId;

  final ScrollController _scrollController = ScrollController();
  final CommentService _commentService = CommentService.instance;
  int _currentLimit = 20;
  bool _hasMore = true;
  bool _loadingMore = false;
  final Map<String, CommentPreview> _commentPreviews = {};


  @override
  void initState() {
    super.initState();
    unawaited(
      CategoryService.instance.ensureLoaded().whenComplete(() {
        if (mounted) setState(() {});
      }),
    );
    if (ProfileService.instance.notifier.value == null) {
      unawaited(ProfileService.instance.loadProfile());
    }
    unawaited(_load());
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 400 &&
        !_loadingMore &&
        _hasMore &&
        !_loading &&
        _filter == _FeedFilter.all) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    try {
      _currentLimit = 20;
      final reports = await _service.allReports(limit: _currentLimit);
      if (!mounted) return;
      setState(() {
        _reports = reports;
        _hasMore = reports.length >= _currentLimit;
        _loading = false;
        _failed = false;
      });
      _loadPreviews(reports);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      _currentLimit += 20;
      final reports = await _service.allReports(limit: _currentLimit);
      if (!mounted) return;
      final existingIds = _reports.map((r) => r.id).toSet();
      final newReports = reports.where((r) => !existingIds.contains(r.id)).toList();
      setState(() {
        _reports = reports;
        _hasMore = reports.length >= _currentLimit && newReports.isNotEmpty;
        _loadingMore = false;
      });
      if (newReports.isNotEmpty) _loadPreviews(newReports);
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _loadPreviews(List<SubmittedReport> reports) {
    for (final report in reports) {
      unawaited(
        _commentService.preview(report.id).then((preview) {
          if (mounted) {
            setState(() => _commentPreviews[report.id] = preview);
          }
        }),
      );
    }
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

  List<SubmittedReport> _filteredReports(UserProfile? profile) {
    return switch (_filter) {
      _FeedFilter.all => _reports,
      _FeedFilter.myWard => [
        for (final report in _reports)
          if (_matchesHomeWard(report, profile)) report,
      ],
      _FeedFilter.kmc => [
        for (final report in _reports)
          if (report.municipality != null &&
              Municipality.fromValue(report.municipality) == Municipality.kmc)
            report,
      ],
      _FeedFilter.lmc => [
        for (final report in _reports)
          if (report.municipality != null &&
              Municipality.fromValue(report.municipality) == Municipality.lmc)
            report,
      ],
    };
  }

  bool _matchesHomeWard(SubmittedReport report, UserProfile? profile) {
    final ward = profile?.homeWard;
    if (ward == null || report.ward != ward) return false;
    final homeMuni = profile?.homeMunicipality;
    if (homeMuni == null || report.municipality == null) return true;
    return Municipality.fromValue(report.municipality) ==
        Municipality.fromValue(homeMuni);
  }

  bool _isMine(SubmittedReport report) {
    final uid = _service.currentUserId;
    return uid != null && report.reporterId == uid;
  }

  Future<void> _editReport(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => EditReportScreen(report: report)),
    );
    if (saved == true && mounted) {
      _showMessage(context.l10n.reportEditSaved);
      await _load();
    }
  }

  Future<void> _withdrawReport(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final confirmed = await showReportWithdrawSheet(context, report);
    if (confirmed != true || !mounted) return;

    setState(() => _busyReportId = report.id);
    try {
      await _service.withdrawReport(report.id);
      if (!mounted) return;
      _showMessage(context.l10n.reportWithdrawn);
      await _load();
    } on ReportLockedException {
      if (!mounted) return;
      _showMessage(context.l10n.reportLockedHint);
      await _load();
    } catch (_) {
      if (mounted) _showMessage(context.l10n.reportWithdrawFailed);
    } finally {
      if (mounted) setState(() => _busyReportId = null);
    }
  }

  Future<void> _shareReport(SubmittedReport report) async {
    HapticFeedback.selectionClick();
    final strings = context.l10n;
    final ward = _wardBadge(report);
    final place = report.locationLabel ?? report.coordinates;
    final text = [
      report.category.label(strings),
      ?ward,
      if (place.isNotEmpty) place,
      report.description,
    ].join(' · ');
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) _showMessage(strings.profileLinkCopied);
    }
  }

  Future<void> _toggleLike(SubmittedReport report) async {
    final uid = _service.currentUserId;
    if (uid == null) {
      _showMessage(context.l10n.feedCommentFailed);
      return;
    }
    final currentlyLiked = report.isLikedBy(uid);
    // Optimistic update.
    setState(() {
      final index = _reports.indexWhere((r) => r.id == report.id);
      if (index < 0) return;
      final updated = currentlyLiked
          ? report.copyWith(
              likedBy: report.likedBy.where((u) => u != uid).toList(),
            )
          : report.copyWith(likedBy: [...report.likedBy, uid]);
      _reports = [..._reports]..[index] = updated;
    });
    try {
      await _service.setLiked(report.id, liked: currentlyLiked);
    } catch (_) {
      // Roll back on failure.
      if (mounted) {
        setState(() {
          final index = _reports.indexWhere((r) => r.id == report.id);
          if (index < 0) return;
          _reports = [..._reports]..[index] = report;
        });
      }
    }
  }

  void _openComments(SubmittedReport report, UserProfile? profile) {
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
        isMine: _isMine(report),
        liveProfile: _isMine(report) ? profile : null,
        commentService: _commentService,
        onCommentAdded: () {
          _commentService.invalidate(report.id);
          unawaited(
            _commentService.preview(report.id, refresh: true).then((p) {
              if (mounted) setState(() => _commentPreviews[report.id] = p);
            }),
          );
        },
      ),
    );
  }

  void _openLightbox(List<String> urls, int initialIndex) {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _FeedPhotoViewerScreen(
          photoUrls: urls,
          initialIndex: initialIndex,
        ),
      ),
    );
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _openDetail(SubmittedReport report, UserProfile? liveProfile) {
    HapticFeedback.selectionClick();
    final mine = _isMine(report);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => _FeedDetailSheet(
        report: report,
        isMine: mine,
        liveProfile: mine ? liveProfile : null,
        busy: _busyReportId == report.id,
        onShare: () => _shareReport(report),
        onOpenPhoto: (index) {
          Navigator.of(sheetContext).pop();
          _openLightbox(report.photoUrls, index);
        },
        onEdit: () {
          Navigator.of(sheetContext).pop();
          _editReport(report);
        },
        onWithdraw: () {
          Navigator.of(sheetContext).pop();
          _withdrawReport(report);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return ValueListenableBuilder<UserProfile?>(
      valueListenable: ProfileService.instance.notifier,
      builder: (context, profile, _) {
        final hasHomeWard = profile?.homeWard != null;
        if (!hasHomeWard && _filter == _FeedFilter.myWard) {
          _filter = _FeedFilter.all;
        }
        final filtered = _filteredReports(profile);

        return Scaffold(
          bottomNavigationBar: NsBottomNav(
            activeIndex: 1,
            onSelect: _onNavSelected,
          ),
          body: NsBackground(
            ambientGlow: true,
            child: SafeArea(
              bottom: false,
              child: RefreshIndicator(
                color: AppColors.primary,
                onRefresh: _load,
                child: ListView(
                  controller: _scrollController,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: const EdgeInsets.only(top: 8, bottom: 28),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 500),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Sticky-style Instagram app bar header
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 10, 6),
                              child: Row(
                                children: [
                                  const NsLogo(size: 30, depth: 0),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                strings.feedTitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 21,
                                                  fontWeight: FontWeight.w900,
                                                  letterSpacing: -0.6,
                                                  color: tokens.heading,
                                                ),
                                              ),
                                            ),
                                            if (!_loading &&
                                                filtered.isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              NsChip(
                                                label: '${filtered.length}',
                                                compact: true,
                                                tone: NsChipTone.green,
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          strings.feedSubtitle,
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
                                    tooltip: strings.retry,
                                    onPressed: _load,
                                    icon: Icon(
                                      Icons.refresh_rounded,
                                      color: tokens.heading,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                              child: _FeedFilterBar(
                                selected: _filter,
                                showMyWard: hasHomeWard,
                                wardNumber: profile?.homeWard,
                                onSelect: (next) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _filter = next);
                                },
                              ),
                            ),
                            if (_loading)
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
                            else if (_failed && _reports.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: _FeedMessageCard(
                                  icon: Icons.cloud_off_rounded,
                                  title: strings.feedLoadFailed,
                                  actionLabel: strings.retry,
                                  onAction: () {
                                    setState(() => _loading = true);
                                    _load();
                                  },
                                ),
                              )
                            else if (filtered.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: _FeedMessageCard(
                                  icon: Icons.dynamic_feed_rounded,
                                  title: strings.feedEmptyTitle,
                                  subtitle: strings.feedEmptyBody,
                                ),
                              )
                            else
                              for (var i = 0; i < filtered.length; i++) ...[
                                _InstagramPostCard(
                                  report: filtered[i],
                                  isMine: _isMine(filtered[i]),
                                  liveProfile: _isMine(filtered[i])
                                      ? profile
                                      : null,
                                  busy: _busyReportId == filtered[i].id,
                                  onTap: () =>
                                      _openDetail(filtered[i], profile),
                                  onOpenPhoto: (index) => _openLightbox(
                                    filtered[i].photoUrls,
                                    index,
                                  ),
                                  onShare: () => _shareReport(filtered[i]),
                                  onEdit: () => _editReport(filtered[i]),
                                  onWithdraw: () =>
                                      _withdrawReport(filtered[i]),
                                  onMore: () =>
                                      _openDetail(filtered[i], profile),
                                  liked: filtered[i].isLikedBy(
                                    _service.currentUserId,
                                  ),
                                  likeCount: filtered[i].likeCount,
                                  commentCount:
                                      _commentPreviews[filtered[i].id]?.count ??
                                          0,
                                  commentPreview:
                                      _commentPreviews[filtered[i].id] ??
                                          CommentPreview.empty,
                                  onLike: () => _toggleLike(filtered[i]),
                                  onComment: () =>
                                      _openComments(filtered[i], profile),
                                ),
                                const SizedBox(height: 10),
                              ],
                            if (_loadingMore)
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
        );
      },
    );
  }
}

class _FeedFilterBar extends StatelessWidget {
  const _FeedFilterBar({
    required this.selected,
    required this.showMyWard,
    required this.wardNumber,
    required this.onSelect,
  });

  final _FeedFilter selected;
  final bool showMyWard;
  final int? wardNumber;
  final ValueChanged<_FeedFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final items = <(_FeedFilter, String)>[
      (_FeedFilter.all, strings.feedFilterAll),
      if (showMyWard)
        (
          _FeedFilter.myWard,
          wardNumber != null
              ? '${strings.feedFilterMyWard} ($wardNumber)'
              : strings.feedFilterMyWard,
        ),
      (_FeedFilter.kmc, Municipality.kmc.code),
      (_FeedFilter.lmc, Municipality.lmc.code),
    ];

    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (filter, label) = items[index];
          final active = filter == selected;
          return GestureDetector(
            onTap: () => onSelect(filter),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? AppColors.primary : tokens.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: active ? AppColors.primaryDark : tokens.border,
                  width: 1.4,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: active ? Colors.white : tokens.heading,
                ),
              ),
            ),
          );
        },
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
      (isMine && liveProfile != null && liveProfile.displayName.trim().isNotEmpty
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
  const _AuthorAvatarRing({
    required this.author,
    this.size = 38,
  });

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
  });

  final List<String> photoUrls;
  final IconData fallbackIcon;
  final ValueChanged<int> onTapPhoto;

  @override
  State<_FeedMediaCarousel> createState() => _FeedMediaCarouselState();
}

class _FeedMediaCarouselState extends State<_FeedMediaCarousel> {
  static final Map<String, double> _ratioCache = {};
  static const double _minRatio = 9 / 16;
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
      stream.removeListener(listener);
    }
    _subscriptions.clear();
  }

  void _resolveRatios() {
    for (final url in widget.photoUrls) {
      if (_ratioCache.containsKey(url) || url.trim().isEmpty) continue;
      final stream = NetworkImage(url).resolve(ImageConfiguration.empty);
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          final width = info.image.width.toDouble();
          final height = info.image.height.toDouble();
          if (width > 0 && height > 0) {
            _ratioCache[url] = (width / height).clamp(_minRatio, _maxRatio);
            if (mounted) setState(() {});
          }
          stream.removeListener(listener);
        },
        onError: (_, _) => stream.removeListener(listener),
      );
      stream.addListener(listener);
      _subscriptions.add((stream, listener));
    }
  }

  double get _activeAspectRatio {
    if (widget.photoUrls.isEmpty) return 4 / 3;
    final currentUrl = widget.photoUrls[_photoIndex.clamp(0, widget.photoUrls.length - 1)];
    return _ratioCache[currentUrl] ?? 4 / 3;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backdrop = isDark ? const Color(0xFF0E1411) : tokens.surfaceSoft;

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 540),
        child: AspectRatio(
          aspectRatio: _activeAspectRatio,
          child: ColoredBox(
            color: backdrop,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  itemCount: widget.photoUrls.length,
                  onPageChanged: (index) =>
                      setState(() => _photoIndex = index),
                  itemBuilder: (_, index) => GestureDetector(
                    onTap: () => widget.onTapPhoto(index),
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
    required this.busy,
    required this.onTap,
    required this.onOpenPhoto,
    required this.onShare,
    required this.onEdit,
    required this.onWithdraw,
    required this.onMore,
    required this.liked,
    required this.likeCount,
    required this.commentCount,
    required this.commentPreview,
    required this.onLike,
    required this.onComment,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final bool busy;
  final VoidCallback onTap;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onShare;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;
  final VoidCallback onMore;
  final bool liked;
  final int likeCount;
  final int commentCount;
  final CommentPreview commentPreview;
  final VoidCallback onLike;
  final VoidCallback onComment;

  @override
  State<_InstagramPostCard> createState() => _InstagramPostCardState();
}

class _InstagramPostCardState extends State<_InstagramPostCard> {
  bool _expanded = false;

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
    final (statusLabel, statusTone) = _reportStatusStyle(report.status, strings);
    final place = report.locationLabel ?? report.coordinates;
    final subLocation = place;

    return Container(
      key: Key('feed-report-${report.id}'),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          top: BorderSide(color: tokens.border.withValues(alpha: 0.7)),
          bottom: BorderSide(color: tokens.border.withValues(alpha: 0.7)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
            offset: const Offset(0, 3),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Instagram-style post header: avatar, name + @username, location.
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(
              children: [
                _AuthorAvatarRing(author: author, size: 36),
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
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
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
                      if (subLocation.isNotEmpty) ...[
                        const SizedBox(height: 1.5),
                        Row(
                          children: [
                            Icon(
                              Icons.place_outlined,
                              size: 11.5,
                              color: tokens.accentText,
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                subLocation,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                NsChip(label: statusLabel, tone: statusTone, compact: true),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onMore,
                  icon: Icon(
                    Icons.more_horiz_rounded,
                    size: 20,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),

          // 2. Full-bleed uncropped media carousel (or category card).
          if (report.photoUrls.isNotEmpty)
            _FeedMediaCarousel(
              photoUrls: report.photoUrls,
              fallbackIcon: report.category.icon,
              onTapPhoto: widget.onOpenPhoto,
            )
          else
            GestureDetector(
              onTap: widget.onTap,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 20,
                ),
                decoration: BoxDecoration(
                  color: tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: tokens.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: tokens.mint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        report.category.icon,
                        size: 22,
                        color: tokens.accentText,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        report.category.label(strings),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // 3. Action & category bar.
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 2),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceSoft,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: tokens.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        report.category.icon,
                        size: 13.5,
                        color: tokens.accentText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        report.category.label(strings),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.heading,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: strings.feedLike,
                  onPressed: widget.onLike,
                  icon: Icon(
                    widget.liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 20,
                    color: widget.liked
                        ? const Color(0xFFE53935)
                        : tokens.heading,
                  ),
                ),
                if (widget.likeCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      '${widget.likeCount}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: strings.feedComments,
                  onPressed: widget.onComment,
                  icon: Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: 19,
                    color: tokens.heading,
                  ),
                ),
                if (widget.commentCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Text(
                      '${widget.commentCount}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                if (widget.isMine && report.canEditOrWithdraw) ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: strings.reportEdit,
                    onPressed: widget.busy ? null : widget.onEdit,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 19,
                      color: tokens.heading,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: strings.reportWithdraw,
                    onPressed: widget.busy ? null : widget.onWithdraw,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: strings.feedShareReport,
                  onPressed: widget.onShare,
                  icon: Icon(
                    Icons.send_outlined,
                    size: 19,
                    color: tokens.heading,
                  ),
                ),
              ],
            ),
          ),

          // 4. Instagram-style inline caption + timestamp.
          GestureDetector(
            onTap: () {
              if (report.description.length > 110) {
                setState(() => _expanded = !_expanded);
              } else {
                widget.onTap();
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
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
                  const SizedBox(height: 5),
                  Text(
                    _relativeTime(report.createdAt, strings).toUpperCase(),
                    style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 0.45,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
                  if (widget.commentPreview.latest.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    for (final c in widget.commentPreview.latest)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${c.captionName(strings.feedCitizen)}  ',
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
                  if (widget.commentCount > widget.commentPreview.latest.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: GestureDetector(
                        onTap: widget.onComment,
                        child: Text(
                          strings.feedViewAllComments(widget.commentCount),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.feedCommentFailed)),
      );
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.feedCommentFailed)),
        );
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
                            _CommentAvatar(comment: c, size: 32),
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
                                  final messenger =
                                      ScaffoldMessenger.of(context);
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
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : Icon(
                            Icons.send_rounded,
                            color: AppColors.primary,
                          ),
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
  const _CommentAvatar({required this.comment, required this.size});

  final ReportComment comment;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorKey = comment.authorAvatarColor;
    final avatarColor = colorKey != null
        ? CitizenAvatarColor.fromKey(colorKey)
        : _deterministicColor(comment.authorId);
    final profile = UserProfile(
      uid: comment.authorId,
      displayName: comment.authorName.isNotEmpty
          ? comment.authorName
          : comment.authorId,
      username: comment.authorUsername,
      photoUrl: comment.authorPhotoUrl,
    );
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
    required this.onShare,
    required this.onOpenPhoto,
    required this.onEdit,
    required this.onWithdraw,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final bool busy;
  final VoidCallback onShare;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final author = _resolveAuthor(report, isMine, liveProfile, strings);
    final (statusLabel, statusTone) = _reportStatusStyle(report.status, strings);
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
                Icon(
                  report.category.icon,
                  size: 16,
                  color: tokens.accentText,
                ),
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
            const SizedBox(height: 16),
            NsOutlineButton(
              label: strings.feedShareReport,
              icon: Icons.send_outlined,
              height: 42,
              onPressed: onShare,
            ),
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

String? _wardBadge(SubmittedReport report) {
  final ward = report.ward;
  if (ward == null) return null;
  if (report.municipality != null) {
    return Municipality.fromValue(report.municipality).wardLabel(ward);
  }
  return 'Ward $ward';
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
