import 'package:material_ui/material_ui.dart';

import '../model/citizen_avatar.dart';
import '../constants/app_theme.dart';
import 'ns_mascot.dart';
import '../viewmodel/ns_citizen_avatar_view_model.dart';

/// The citizen's initials on their chosen colour, with an optional mascot
/// badge. Used on the home header, the profile header and the account sheet so
/// one avatar style follows the citizen everywhere.
class NsCitizenAvatar extends StatelessWidget {
  const NsCitizenAvatar({
    super.key,
    required this.initials,
    this.color = CitizenAvatarColor.fallback,
    this.size = 40,
    this.showBadge = false,
  });

  final String initials;
  final CitizenAvatarColor color;
  final double size;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    final viewModel = NsCitizenAvatarViewModel(size: size, color: color);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: viewModel.gradient,
              border: Border.all(
                color: color.foreground.withValues(alpha: 0.45),
                width: viewModel.borderWidth,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: viewModel.shadowBlur,
                  offset: viewModel.shadowOffset,
                ),
              ],
            ),
            child: Text(
              initials,
              maxLines: 1,
              style: TextStyle(
                fontSize: viewModel.fontSize,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.4,
                color: color.foreground,
              ),
            ),
          ),
          if (showBadge)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: viewModel.badgeSize,
                height: viewModel.badgeSize,
                padding: EdgeInsets.all(viewModel.badgeSize * 0.1),
                decoration: BoxDecoration(
                  color: NsColors.of(context).surface,
                  shape: BoxShape.circle,
                ),
                child: NsMascot(
                  size: viewModel.badgeSize * 0.8,
                  mood: NsMascotMood.happy,
                  look: const Offset(0, 0.3),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
