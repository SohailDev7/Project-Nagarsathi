import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../repo/notification_store.dart';

import '../viewmodel/notifications_view_model.dart';
import '../constants/app_strings.dart';
import '../model/app_notification.dart';
import '../repo/report_notification_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_shimmer.dart';

/// Signed-in citizen notification history (US-27 Phase 5).
///
/// Shows the newest notifications first, marks rows read, and opens the public
/// report timeline when a notification with a valid report id is tapped.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    this.viewModel,
    this.onOpenReport,
    this.onOpenReports,
  });

  /// Injectable for tests; when null the screen owns its view model.
  final NotificationsViewModel? viewModel;

  /// Opens a report for a notification tap. Returns false when the payload
  /// cannot be opened. Defaults to the app-wide coordinator.
  final bool Function(ReportNotificationPayload payload)? onOpenReport;

  /// Existing local bell callback: opens the citizen feed for a report event.
  final VoidCallback? onOpenReports;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final NotificationsViewModel _viewModel;
  late final bool _ownsViewModel;

  @override
  void initState() {
    super.initState();
    _ownsViewModel = widget.viewModel == null;
    _viewModel = widget.viewModel ?? NotificationsViewModel();
    _viewModel.start();
    unawaited(NotificationStore.instance.load());
  }

  @override
  void dispose() {
    if (_ownsViewModel) _viewModel.dispose();
    super.dispose();
  }

  void _showMessage(String text) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _markOneRead(ReportNotification notification) async {
    final ok = await _viewModel.markRead(notification.id);
    if (!ok && mounted) {
      _showMessage(context.l10n.notificationsUpdateFailed);
    }
  }

  Future<void> _markAllRead() async {
    final ok = await _viewModel.markAllRead();
    if (!ok && mounted) {
      _showMessage(context.l10n.notificationsMarkAllFailed);
    }
  }

  Future<void> _dispute(
    ReportNotification notification, {
    bool appeal = false,
  }) async {
    final choice = await showModalBottomSheet<_DisputeChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _DisputeSheet(appeal: appeal),
    );
    if (choice == null || !mounted) return;
    final ok = await _viewModel.disputeFlag(
      notification.reportId,
      reason: choice.reason,
      message: choice.message,
    );
    if (!mounted) return;
    _showMessage(
      ok
          ? (appeal
                ? 'Appeal sent. An admin will review it.'
                : 'Dispute sent. An admin will review your report.')
          : 'Could not send the dispute. Try again.',
    );
  }

  Future<void> _openNotification(ReportNotification notification) async {
    // Marking read is best effort; a tap still opens the report if the write
    // fails, so the user can always reach their report.
    unawaited(_viewModel.markRead(notification.id));
    final payload = notification.toPayload();
    if (payload == null) {
      _showMessage(context.l10n.notificationsNoReport);
      return;
    }
    final opener =
        widget.onOpenReport ??
        (ReportNotificationPayload value) =>
            ReportNotificationCoordinator.instance.handleTap(value);
    final opened = opener(payload);
    if (!opened && mounted) {
      _showMessage(context.l10n.notificationsNoReport);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _viewModel,
              NotificationStore.instance,
            ]),
            builder: (context, _) => Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: NsTokens.maxContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                      child: Row(
                        children: [
                          const NsBackButton(),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              strings.notificationsTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16.5,
                                height: 1.05,
                                fontWeight: FontWeight.w900,
                                color: tokens.heading,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (NotificationStore.instance.items.isNotEmpty)
                            TextButton(
                              onPressed: () {
                                NotificationStore.instance.markAllRead();
                                if (_viewModel.hasUnread) _markAllRead();
                              },
                              child: const Text('Mark all read'),
                            )
                          else
                            _MarkAllButton(
                              key: const Key('notifications-mark-all'),
                              label: strings.notificationsMarkAllRead,
                              enabled:
                                  _viewModel.hasUnread && !_viewModel.loading,
                              onTap: _markAllRead,
                            ),
                        ],
                      ),
                    ),
                    Expanded(child: _buildBody(context)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openLocalNotification(
    BuildContext context,
    AppNotification item,
  ) async {
    await NotificationStore.instance.markRead(item.id);
    if (!context.mounted) return;
    if (item.isUpdate) return;
    final reportId = item.reportId?.trim() ?? '';
    if (reportId.isNotEmpty) {
      final payload = ReportNotificationPayload(
        type: item.type == AppNotificationType.comment
            ? reportCommentNotificationType
            : reportStatusNotificationType,
        reportId: reportId,
        title: item.title,
        body: item.body,
        notificationId: item.id,
      );
      if (ReportNotificationCoordinator.instance.handleTap(payload)) return;
    }
    Navigator.of(context).pop();
    widget.onOpenReports?.call();
  }

  /// Server history and local device notifications, newest first.
  ///
  /// Rows with the same id are one event: the server row wins because it carries
  /// the read flag Firestore stores. Local-only rows (such as a submitted
  /// notice) stay visible beside the server history.
  List<_BellEntry> _mergedEntries() {
    final entries = <_BellEntry>[];
    final seen = <String>{};
    for (final item in _viewModel.notifications) {
      if (!seen.add(item.id)) continue;
      entries.add(_BellEntry.server(item));
    }
    for (final item in NotificationStore.instance.items) {
      if (!seen.add(item.id)) continue;
      entries.add(_BellEntry.local(item));
    }
    entries.sort((left, right) {
      final a = left.createdAt;
      final b = right.createdAt;
      if (a == null && b == null) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return b.compareTo(a);
    });
    return entries;
  }

  Widget _buildBody(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    final entries = _mergedEntries();
    if (entries.isNotEmpty) {
      return ListView.separated(
        key: const Key('notifications-list'),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final entry = entries[index];
          final local = entry.local;
          if (local != null) {
            return _LocalNotificationTile(
              key: ValueKey('local-notification-${local.id}'),
              notification: local,
              onTap: () => _openLocalNotification(context, local),
            );
          }
          final server = entry.server!;
          return _NotificationTile(
            key: ValueKey('notification-${server.id}'),
            notification: server,
            onTap: () => _openNotification(server),
            onMarkRead: server.read ? null : () => _markOneRead(server),
            onDispute: server.canDisputeNow ? () => _dispute(server) : null,
            onAppeal: server.canAppealNow
                ? () => _dispute(server, appeal: true)
                : null,
          );
        },
      );
    }
    if (_viewModel.isUnauthenticated) return _EmptyBell(tokens: tokens);

    if (_viewModel.loading) {
      return const _NotificationsSkeleton(key: Key('notifications-loading'));
    }

    if (_viewModel.loadError != null) {
      final message = _viewModel.isUnauthenticated
          ? strings.notificationsSignInRequired
          : strings.notificationsLoadFailed;
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.cloud_off_rounded, size: 34, color: tokens.muted),
              const SizedBox(height: 12),
              Text(
                message,
                key: const Key('notifications-error'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 16),
              NsOutlineButton(
                key: const Key('notifications-retry'),
                label: strings.retry,
                icon: Icons.refresh_rounded,
                onPressed: _viewModel.retry,
              ),
            ],
          ),
        ),
      );
    }

    final items = _viewModel.notifications;
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.notifications_none_rounded,
                size: 40,
                color: tokens.muted,
              ),
              const SizedBox(height: 12),
              Text(
                strings.notificationsEmptyTitle,
                key: const Key('notifications-empty-title'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                strings.notificationsEmptyBody,
                key: const Key('notifications-empty-body'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      key: const Key('notifications-list'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = items[index];
        return _NotificationTile(
          key: ValueKey('notification-${item.id}'),
          notification: item,
          onTap: () => _openNotification(item),
          onMarkRead: item.read ? null : () => _markOneRead(item),
          onDispute: item.canDisputeNow ? () => _dispute(item) : null,
          onAppeal: item.canAppealNow
              ? () => _dispute(item, appeal: true)
              : null,
        );
      },
    );
  }
}

class _MarkAllButton extends StatelessWidget {
  const _MarkAllButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final color = enabled ? tokens.accentText : tokens.muted;

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.done_all_rounded, size: 17, color: color),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: color,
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

class _BellEntry {
  const _BellEntry.local(this.local) : server = null;
  const _BellEntry.server(this.server) : local = null;

  final AppNotification? local;
  final ReportNotification? server;

  String get id => local?.id ?? server!.id;
  DateTime? get createdAt => local?.createdAt ?? server?.createdAt;
}

/// Shimmer cards that match a notification row while the first page loads.
class _NotificationsSkeleton extends StatelessWidget {
  const _NotificationsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return NsShimmer(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: 4,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, _) => const _NotificationSkeletonCard(),
      ),
    );
  }
}

class _NotificationSkeletonCard extends StatelessWidget {
  const _NotificationSkeletonCard();

  @override
  Widget build(BuildContext context) {
    return const NsSkeletonCard(
      radius: 20,
      padding: EdgeInsets.fromLTRB(14, 14, 12, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NsSkeletonBox(width: 38, height: 38, circle: true),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NsSkeletonLine(widthFactor: 0.7),
                SizedBox(height: 8),
                NsSkeletonLine(widthFactor: 0.95, height: 10),
                SizedBox(height: 6),
                NsSkeletonLine(widthFactor: 0.55, height: 10),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    super.key,
    required this.notification,
    required this.onTap,
    required this.onMarkRead,
    this.onDispute,
    this.onAppeal,
  });

  final ReportNotification notification;
  final VoidCallback onTap;
  final VoidCallback? onMarkRead;
  final VoidCallback? onDispute;
  final VoidCallback? onAppeal;

  IconData get _icon {
    if (notification.type == reportCommentNotificationType ||
        notification.type == reportCommentSupporterNotificationType) {
      return Icons.forum_rounded;
    }
    if (notification.isUnread) return Icons.notifications_active_rounded;
    return Icons.notifications_none_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final strings = context.l10n;
    final unread = notification.isUnread;
    final time = _formatTime(notification.createdAt);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NsTokens.cardRadius),
        child: NsCard(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          borderColor: unread ? tokens.accentBright : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: unread ? tokens.mint : tokens.surfaceSoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: tokens.border, width: 1),
                ),
                child: Icon(
                  _icon,
                  size: 18,
                  color: unread ? tokens.accentText : tokens.muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            notification.title.isEmpty
                                ? strings.timelineUntitled
                                : notification.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.25,
                              fontWeight: unread
                                  ? FontWeight.w900
                                  : FontWeight.w700,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        if (unread) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(top: 4),
                            decoration: BoxDecoration(
                              color: tokens.accentBright,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (notification.body.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        notification.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: tokens.ink,
                        ),
                      ),
                    ],
                    if (notification.isModerationWarning) ...[
                      const SizedBox(height: 8),
                      if (notification.canDisputeNow && onDispute != null)
                        OutlinedButton.icon(
                          key: ValueKey(
                            'notification-dispute-${notification.id}',
                          ),
                          onPressed: onDispute,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: tokens.accentText,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                          ),
                          icon: const Icon(
                            Icons.gavel_rounded,
                            size: 15,
                          ),
                          label: const Text('Dispute'),
                        )
                      else if (notification.hasPendingDispute)
                        Text(
                          'Dispute pending review',
                          key: ValueKey(
                            'notification-dispute-pending-${notification.id}',
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.accentText,
                          ),
                        )
                      else if (notification.disputeAccepted)
                        Text(
                          'Dispute accepted · report restored',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.accentText,
                          ),
                        )
                      else if (notification.disputeUpheld)
                        Text(
                          'Dispute reviewed · flag upheld',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.muted,
                          ),
                        ),
                      if (notification.canAppealNow && onAppeal != null) ...[
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          key: ValueKey(
                            'notification-appeal-${notification.id}',
                          ),
                          onPressed: onAppeal,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: tokens.accentText,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                          ),
                          icon: const Icon(Icons.replay_rounded, size: 15),
                          label: const Text('Appeal'),
                        ),
                      ],
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              if (time.isNotEmpty)
                                Flexible(
                                  child: Text(
                                    time,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ),
                              if (time.isNotEmpty) const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: unread
                                      ? tokens.mint
                                      : tokens.surfaceSoft,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: tokens.border,
                                    width: 1,
                                  ),
                                ),
                                child: Text(
                                  unread
                                      ? strings.notificationsUnread
                                      : strings.notificationsRead,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: unread
                                        ? tokens.accentText
                                        : tokens.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (onMarkRead != null)
                          Semantics(
                            button: true,
                            label: strings.notificationsMarkRead,
                            child: InkWell(
                              key: ValueKey(
                                'notification-mark-read-${notification.id}',
                              ),
                              onTap: onMarkRead,
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.all(5),
                                child: Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 19,
                                  color: tokens.muted,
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
      ),
    );
  }

  static String _formatTime(DateTime? value) {
    if (value == null) return '';
    final local = value.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.day}/${local.month}/${local.year} · $hour:$minute';
  }
}

/// Local bell tile (existing teammate feed notification UI).
class _LocalNotificationTile extends StatelessWidget {
  const _LocalNotificationTile({
    super.key,
    required this.notification,
    required this.onTap,
  });

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: notification.read
                  ? tokens.hairline
                  : tokens.accentText.withValues(alpha: 0.35),
              width: 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                notification.read
                    ? Icons.notifications_none_rounded
                    : Icons.notifications_active_rounded,
                size: 20,
                color: notification.read ? tokens.muted : tokens.accentText,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notification.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: notification.read
                            ? FontWeight.w600
                            : FontWeight.w700,
                        color: tokens.ink,
                      ),
                    ),
                    if (notification.body.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        notification.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                          color: tokens.muted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      _timeAgo(notification.createdAt),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 19, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBell extends StatelessWidget {
  const _EmptyBell({required this.tokens});

  final NsColors tokens;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.notifications_none_rounded,
                size: 26,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'No notifications yet',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.heading,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Report updates and new app versions will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: tokens.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _timeAgo(DateTime createdAt) {
  final diff = DateTime.now().difference(createdAt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return '${diff.inDays} d ago';
  final local = createdAt;
  return '${local.day}/${local.month}/${local.year}';
}

class _DisputeChoice {
  const _DisputeChoice({required this.reason, this.message});

  final String reason;
  final String? message;
}

/// Preset dispute and appeal reasons plus an optional note.
class _DisputeSheet extends StatefulWidget {
  const _DisputeSheet({this.appeal = false});

  final bool appeal;

  @override
  State<_DisputeSheet> createState() => _DisputeSheetState();
}

class _DisputeSheetState extends State<_DisputeSheet> {
  static const _reasons = <(String, String)>[
    ('not_spam', 'This is not spam'),
    ('wrong_photo', 'The photo does not match'),
    ('already_fixed', 'The issue is already fixed'),
    ('other', 'Another reason'),
  ];

  final TextEditingController _note = TextEditingController();
  String _reason = 'not_spam';

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 18 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.appeal ? 'Appeal the flag' : 'Dispute the flag',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Pick a reason and add a note if you want. An admin will review it.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 12),
            for (final entry in _reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ChoiceChip(
                  key: Key('dispute-reason-${entry.$1}'),
                  label: Text(entry.$2),
                  selected: _reason == entry.$1,
                  onSelected: (_) => setState(() => _reason = entry.$1),
                ),
              ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('dispute-note-field'),
              controller: _note,
              maxLines: 3,
              maxLength: 500,
              decoration: const InputDecoration(
                hintText: 'Add a short note (optional)',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('confirm-dispute'),
              onPressed: () {
                final note = _note.text.trim();
                Navigator.of(context).pop(
                  _DisputeChoice(
                    reason: _reason,
                    message: note.isEmpty ? null : note,
                  ),
                );
              },
              child: Text(widget.appeal ? 'Send appeal' : 'Send dispute'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the notifications list from anywhere.
Future<void> openNotifications(
  BuildContext context, {
  VoidCallback? onOpenReports,
}) {
  return Navigator.of(context).push<void>(
    NsPageRoute<void>(
      builder: (_) => NotificationsScreen(onOpenReports: onOpenReports),
    ),
  );
}
