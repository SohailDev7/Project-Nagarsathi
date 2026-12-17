import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../repo/session_service.dart';
import '../constants/app_theme.dart';
import 'ns_ios_alert.dart';
import '../viewmodel/remember_me_view_model.dart';

/// Asks the user to keep this device signed in, right after sign-in.
///
/// The look follows a native iOS alert: a small centered panel, a quiet
/// category line, a short message, and two equal actions separated by
/// hairlines in both light and dark mode.
class NsRememberMeNotification extends StatelessWidget {
  const NsRememberMeNotification({
    super.key,
    required this.onRemember,
    required this.onDismiss,
    this.isStaff = false,
  });

  final VoidCallback onRemember;
  final VoidCallback onDismiss;
  final bool isStaff;

  @override
  Widget build(BuildContext context) {
    return NsIosAlertCard(
      eyebrow: isStaff ? 'STAFF & ADMIN • SECURITY' : 'NAGARSATHI • SECURITY',
      icon: isStaff
          ? Icons.admin_panel_settings_rounded
          : Icons.lock_person_rounded,
      title: 'Remember me on this device?',
      message: isStaff
          ? 'Stay signed in on this device so you can quickly manage '
                'municipality duties, respond to reports, and access admin '
                'tools without signing in each time.'
          : 'Stay signed in on this device so you can report civic issues, '
                'track community updates, and view your profile without typing '
                'your password each time.',
      cancelLabel: 'Not now',
      confirmLabel: 'Remember me',
      onCancel: () {
        HapticFeedback.selectionClick();
        onDismiss();
      },
      onConfirm: () {
        HapticFeedback.mediumImpact();
        onRemember();
      },
    );
  }
}

/// Shows the "Remember me" alert after sign-in.
///
/// Returns `true` if the user enabled remember me, `false` if they declined, or
/// `null` if the alert was dismissed by tapping outside.
Future<bool?> showRememberMeNotification({
  required BuildContext context,
  bool isStaff = false,
  String? staffIdentifier,
  bool isPhone = false,
  bool isSuperAdmin = false,
  bool isWorker = false,
  SessionService sessionService = const SessionService(),
}) async {
  final viewModel = RememberMeViewModel(
    isStaff: isStaff,
    staffIdentifier: staffIdentifier,
    isPhone: isPhone,
    isSuperAdmin: isSuperAdmin,
    isWorker: isWorker,
    sessionService: sessionService,
  );

  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Remember me notification',
    barrierColor: Colors.black.withValues(alpha: 0.3),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: NsRememberMeNotification(
              isStaff: isStaff,
              onDismiss: () => Navigator.of(
                dialogContext,
                rootNavigator: true,
              ).pop(false),
              onRemember: () => Navigator.of(
                dialogContext,
                rootNavigator: true,
              ).pop(true),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.08, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );

  if (result == true) {
    await viewModel.remember();
    if (context.mounted) _showRememberConfirmation(context);
  } else {
    // A barrier tap or "Not now" keeps this device from remembering the
    // session.
    await viewModel.dismiss();
  }

  return result;
}

void _showRememberConfirmation(BuildContext context) {
  try {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final tokens = NsColors.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: Colors.transparent,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        duration: const Duration(seconds: 2),
        content: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: tokens.accentText,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Remember me enabled for this device.',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  } catch (_) {
    // If no Scaffold is available in context, ignore gracefully.
  }
}
