import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/citizen_avatar.dart';
import '../model/civic_report.dart';
import '../model/report_comment.dart';
import '../model/user_profile.dart';
import '../repo/anonymous_identity_service.dart';
import '../repo/comment_service.dart';
import '../repo/profile_service.dart';
import 'feed_detail_sheet.dart';
import 'feed_shared.dart';
import 'ns_user_avatar.dart';

/// The expandable report sheet: a Reddit-style post on top, an inline comment
/// thread below it, and a pinned composer that stays above the keyboard.
///
/// The sheet is hosted in a [DraggableScrollableSheet] so it opens at a
/// medium detent and expands to large. [scrollController] is the sheet's
/// scroll controller, wired to the post + comments list.
class FeedReportSheet extends StatefulWidget {
  const FeedReportSheet({
    super.key,
    required this.report,
    required this.isMine,
    required this.liveProfile,
    required this.busy,
    required this.scrollController,
    required this.onOpenPhoto,
    required this.onEdit,
    required this.onWithdraw,
    this.onReopen,
    this.onOpenTimeline,
    this.onViewResolution,
    this.upvoted = false,
    this.onUpvote,
    this.downvoted = false,
    this.onDownvote,
    this.commentService,
    this.onCommentAdded,
  });

  final SubmittedReport report;
  final bool isMine;
  final UserProfile? liveProfile;
  final bool busy;
  final ScrollController scrollController;
  final ValueChanged<int> onOpenPhoto;
  final VoidCallback onEdit;
  final VoidCallback onWithdraw;
  final VoidCallback? onReopen;
  final VoidCallback? onOpenTimeline;
  final VoidCallback? onViewResolution;
  final bool upvoted;
  final VoidCallback? onUpvote;
  final bool downvoted;
  final VoidCallback? onDownvote;
  final CommentService? commentService;
  final VoidCallback? onCommentAdded;

  @override
  State<FeedReportSheet> createState() => _FeedReportSheetState();
}

class _FeedReportSheetState extends State<FeedReportSheet> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _composerFocus = FocusNode();
  Stream<List<ReportComment>>? _commentsStream;
  bool _sending = false;
  bool _anonymous = false;
  double _grabberDrag = 0;

  @override
  void initState() {
    super.initState();
    _bindStream();
    _composerFocus.addListener(_onComposerFocus);
  }

  void _onComposerFocus() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant FeedReportSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.commentService != widget.commentService ||
        oldWidget.report.id != widget.report.id) {
      _bindStream();
    }
  }

  void _bindStream() {
    final service = widget.commentService;
    if (service == null) {
      _commentsStream = null;
      return;
    }
    try {
      _commentsStream = service.watch(widget.report.id);
    } catch (_) {
      // Firebase can be unavailable in tests or offline; the sheet still
      // opens with the post and an empty thread instead of crashing.
      _commentsStream = null;
    }
  }

  @override
  void dispose() {
    _composerFocus.removeListener(_onComposerFocus);
    _composerFocus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _dismissFromGrabber(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final draggedDown = _grabberDrag > 48;
    _grabberDrag = 0;
    if (velocity > 260 || draggedDown) Navigator.of(context).maybePop();
  }

  Future<void> _send() async {
    final service = widget.commentService;
    final text = _controller.text.trim();
    if (service == null || text.isEmpty || _sending) return;
    final uid = service.currentUserId;
    if (uid == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.feedCommentFailed)));
      return;
    }
    setState(() => _sending = true);
    final currentProfile = ProfileService.instance.notifier.value;
    try {
      await service.add(
        reportId: widget.report.id,
        body: text,
        authorName: currentProfile?.displayName ?? '',
        authorUsername: currentProfile?.username,
        authorPhotoUrl: currentProfile?.photoUrl,
        authorAvatarColor: currentProfile?.avatarColor,
        isAnonymous: _anonymous,
      );
      if (!mounted) return;
      HapticFeedback.selectionClick();
      _controller.clear();
      _composerFocus.unfocus();
      widget.onCommentAdded?.call();
    } on CommentException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message)));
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

  Future<void> _deleteComment(ReportComment comment) async {
    final service = widget.commentService;
    if (service == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await service.delete(
        widget.report.id,
        comment.id,
        isAnonymous: comment.isAnonymous,
      );
      widget.onCommentAdded?.call();
    } on CommentException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final service = widget.commentService;

    // While the citizen types a comment, show only the comment box so the
    // sheet stays calm. Closing the keyboard brings the post back.
    if (service != null && _composerFocus.hasFocus) {
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: Material(
          color: tokens.surface,
          child: Column(
            children: [
              Expanded(
                child: GestureDetector(
                  key: const Key('feed-comment-typing-space'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _composerFocus.unfocus(),
                  child: const SizedBox.expand(),
                ),
              ),
              _buildComposer(context, strings, tokens),
            ],
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Material(
        color: tokens.surface,
        child: Column(
          children: [
            // Grabber + accessible close. The header stays fixed while the
            // post and comments scroll underneath it.
            SizedBox(
              height: 44,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onVerticalDragStart: (_) => _grabberDrag = 0,
                    onVerticalDragUpdate: (details) =>
                        _grabberDrag += details.primaryDelta ?? 0,
                    onVerticalDragCancel: () => _grabberDrag = 0,
                    onVerticalDragEnd: _dismissFromGrabber,
                    child: SizedBox(
                      height: 44,
                      width: 120,
                      child: Center(
                        child: Container(
                          width: 38,
                          height: 5,
                          decoration: BoxDecoration(
                            color: tokens.muted.withValues(alpha: 0.42),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 4,
                    top: 0,
                    child: IconButton(
                      tooltip: strings.close,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: tokens.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                controller: widget.scrollController,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.only(bottom: 12),
                children: [
                  FeedDetailContent(
                    report: widget.report,
                    isMine: widget.isMine,
                    liveProfile: widget.liveProfile,
                    busy: widget.busy,
                    upvoted: widget.upvoted,
                    onUpvote: widget.onUpvote,
                    downvoted: widget.downvoted,
                    onDownvote: widget.onDownvote,
                    onOpenPhoto: widget.onOpenPhoto,
                    onEdit: widget.onEdit,
                    onWithdraw: widget.onWithdraw,
                    onReopen: widget.onReopen,
                    onOpenTimeline: widget.onOpenTimeline,
                    onViewResolution: widget.onViewResolution,
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                  ),
                  if (service != null)
                    _buildCommentsSection(context, strings, tokens, service),
                ],
              ),
            ),
            if (service != null) _buildComposer(context, strings, tokens),
          ],
        ),
      ),
    );
  }

  Widget _buildCommentsSection(
    BuildContext context,
    AppStrings strings,
    NsColors tokens,
    CommentService service,
  ) {
    final currentUid = service.currentUserId;
    final ownerTag = AnonymousIdentityService.instance.cachedOwnerTag;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: StreamBuilder<List<ReportComment>>(
        stream: _commentsStream,
        builder: (context, snapshot) {
          final comments = snapshot.data ?? const <ReportComment>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.forum_outlined,
                    size: 17,
                    color: tokens.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      comments.isEmpty
                          ? strings.communityCommentsTitle
                          : '${strings.communityCommentsTitle} (${comments.length})',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (comments.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 20,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 22,
                        color: tokens.muted,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.feedNoCommentsYet,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: tokens.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final comment in comments)
                  Builder(
                    builder: (context) {
                      final isAuthor = comment.isMine(
                        currentUid,
                        ownerTag: ownerTag,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _CommentAvatar(
                              comment: comment,
                              size: 32,
                              isMine: isAuthor,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 6,
                                    runSpacing: 1,
                                    children: [
                                      Text(
                                        comment.isAnonymous
                                            ? strings.feedAnonymousCitizen
                                            : comment.captionName(
                                                strings.feedCitizen,
                                              ),
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.heading,
                                        ),
                                      ),
                                      Text(
                                        '· ${feedRelativeTime(comment.createdAt, strings)}',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: tokens.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    comment.body,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      height: 1.38,
                                      fontWeight: FontWeight.w500,
                                      color: tokens.ink,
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
                                  tooltip: strings.feedDeleteComment,
                                  padding: EdgeInsets.zero,
                                  onPressed: () => _deleteComment(comment),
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
          );
        },
      ),
    );
  }

  Widget _buildComposer(
    BuildContext context,
    AppStrings strings,
    NsColors tokens,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          top: BorderSide(
            color: tokens.hairline.withValues(alpha: 0.5),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 6),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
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
                        : (value) => setState(() => _anonymous = value),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      decoration: BoxDecoration(
                        color: tokens.surfaceSoft,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: TextField(
                        controller: _controller,
                        focusNode: _composerFocus,
                        maxLength: CommentService.maxLength,
                        maxLines: 3,
                        minLines: 1,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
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
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Tooltip(
                    message: strings.feedCommentSend,
                    child: Semantics(
                      button: true,
                      label: strings.feedCommentSend,
                      child: Material(
                        color: tokens.primaryStrong,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: _sending ? null : _send,
                          child: SizedBox(
                            width: 44,
                            height: 44,
                            child: _sending
                                ? const Padding(
                                    padding: EdgeInsets.all(12),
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
                    ),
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
