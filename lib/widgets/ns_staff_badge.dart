import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/app_theme.dart';
import 'ns_pressable.dart';
import 'view_models/ns_staff_badge_view_model.dart';

/// Always-visible top-bar entry point into the staff portal.
class NsStaffPortalLink extends StatelessWidget {
  const NsStaffPortalLink({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    const viewModel = NsStaffPortalLinkViewModel();

    return NsPressable(
      onTap: onTap,
      color: AppColors.forest,
      borderColor: AppColors.forestSoft,
      shadowColor: const Color(0xFF0C241A),
      depth: 3,
      radius: 999,
      expand: false,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      semanticLabel: 'Staff portal',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.badge_rounded,
            size: 14,
            color: viewModel.iconColor(tokens),
          ),
          const SizedBox(width: 6),
          const Text(
            'Staff portal',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.1,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

/// Identifies the staff area without changing the shared app branding.
class NsStaffBadge extends StatelessWidget {
  const NsStaffBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final viewModel = NsStaffBadgeViewModel(compact: compact);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: viewModel.horizontalPadding,
        vertical: viewModel.verticalPadding,
      ),
      decoration: BoxDecoration(
        color: AppColors.forest,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.primary, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.forest.withValues(alpha: 0.18),
            offset: const Offset(0, 2),
            blurRadius: 0,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.badge_rounded,
            size: viewModel.iconSize,
            color: tokens.accentBright,
          ),
          const SizedBox(width: 6),
          Text(
            AppStrings.of(context).staffBadgeShort,
            style: TextStyle(
              fontSize: viewModel.fontSize,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: 0.8,
            ),
          ),
        ],
      ),
    );
  }
}
