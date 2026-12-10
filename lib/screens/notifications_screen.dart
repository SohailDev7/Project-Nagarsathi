import 'package:material_ui/material_ui.dart';

import '../models/app_notification.dart';
import '../services/notification_store.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_entrance.dart';
import '../widgets/ns_route.dart';

/// Full list behind the home bell: report events and app updates, newest first.
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key, this.onOpenReports});

  /// Called when a report notification is opened, so home can show the feed.
  final VoidCallback? onOpenReports;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Scaffold(
      backgroundColor: tokens.background,
      appBar: AppBar(
        backgroundColor: tokens.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.chevron_left_rounded, size: 30),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Notifications',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: tokens.heading,
            letterSpacing: -0.3,
          ),
        ),
        actions: [
          ListenableBuilder(
            listenable: NotificationStore.instance,
            builder: (context, _) {
              if (NotificationStore.instance.items.isEmpty) {
                return const SizedBox.shrink();
              }
              return TextButton(
                onPressed: NotificationStore.instance.markAllRead,
                child: const Text('Mark all read'),
              );
            },
          ),
        ],
      ),
      body: NsBackground(
        child: NsEntrance(
          child: ListenableBuilder(
            listenable: NotificationStore.instance,
            builder: (context, _) {
              final items = NotificationStore.instance.items;
              if (items.isEmpty) {
                return _EmptyBell(tokens: tokens);
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return _NotificationTile(
                    notification: item,
                    onTap: () => _open(context, item),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, AppNotification item) async {
    await NotificationStore.instance.markRead(item.id);
    if (item.isUpdate || !context.mounted) return;
    Navigator.of(context).pop();
    onOpenReports?.call();
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final (icon, tint) = switch (notification.type) {
      AppNotificationType.submitted => (
        Icons.outbox_rounded,
        AppColors.sky,
      ),
      AppNotificationType.accepted => (
        Icons.verified_rounded,
        AppColors.primary,
      ),
      AppNotificationType.rejected => (
        Icons.cancel_rounded,
        AppColors.error,
      ),
      AppNotificationType.resolved => (
        Icons.check_circle_rounded,
        AppColors.primary,
      ),
      AppNotificationType.comment => (
        Icons.chat_bubble_rounded,
        AppColors.sun,
      ),
      AppNotificationType.update => (
        Icons.system_update_rounded,
        AppColors.sky,
      ),
      AppNotificationType.general => (
        Icons.notifications_rounded,
        AppColors.primary,
      ),
    };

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
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 19, color: tokens.accentText),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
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
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        if (!notification.read) ...[
                          const SizedBox(width: 8),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (notification.body.isNotEmpty) ...[
                      const SizedBox(height: 3),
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
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: tokens.muted,
              ),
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
