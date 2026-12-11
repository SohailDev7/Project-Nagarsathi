import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

/// Shows a centered, iOS-style alert and returns `true` for the main action,
/// `false` for the cancel action, and `null` when dismissed outside.
Future<bool?> showNsIosAlert({
  required BuildContext context,
  required String title,
  required String cancelLabel,
  required String confirmLabel,
  String? message,
  String? eyebrow,
  IconData? icon,
  Widget? content,
  bool destructive = false,
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: title,
    barrierColor: Colors.black.withValues(alpha: 0.3),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: NsIosAlertCard(
              eyebrow: eyebrow,
              icon: icon,
              title: title,
              message: message,
              content: content,
              cancelLabel: cancelLabel,
              confirmLabel: confirmLabel,
              destructive: destructive,
              onCancel: () => Navigator.of(
                dialogContext,
                rootNavigator: true,
              ).pop(false),
              onConfirm: () => Navigator.of(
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
}

/// The visual card of an iOS alert: rounded panel, optional icon and eyebrow,
/// a message, then one divider row with two actions.
class NsIosAlertCard extends StatelessWidget {
  const NsIosAlertCard({
    super.key,
    required this.title,
    required this.cancelLabel,
    required this.confirmLabel,
    this.message,
    this.eyebrow,
    this.icon,
    this.content,
    this.destructive = false,
    this.onCancel,
    this.onConfirm,
  });

  final String title;
  final String cancelLabel;
  final String confirmLabel;
  final String? message;
  final String? eyebrow;
  final IconData? icon;
  final Widget? content;
  final bool destructive;
  final VoidCallback? onCancel;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: tokens.mint,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 26, color: tokens.accentText),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (eyebrow != null) ...[
                    Text(
                      eyebrow!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 5),
                  ],
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                      color: tokens.heading,
                    ),
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.38,
                        fontWeight: FontWeight.w400,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                  if (content != null) ...[
                    const SizedBox(height: 14),
                    content!,
                  ],
                ],
              ),
            ),
          ),
          Container(height: 0.66, color: tokens.hairline),
          SizedBox(
            height: 44,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _AlertAction(
                    label: cancelLabel,
                    color: scheme.primary,
                    onPressed: onCancel,
                  ),
                ),
                Container(width: 0.66, color: tokens.hairline),
                Expanded(
                  child: _AlertAction(
                    label: confirmLabel,
                    color: destructive ? scheme.error : scheme.primary,
                    bold: true,
                    onPressed: onConfirm,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertAction extends StatelessWidget {
  const _AlertAction({
    required this.label,
    required this.color,
    this.bold = false,
    this.onPressed,
  });

  final String label;
  final Color color;
  final bool bold;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
