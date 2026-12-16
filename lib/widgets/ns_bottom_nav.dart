import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../viewmodel/ns_bottom_nav_view_model.dart';

/// The translucent tab bar shared by the citizen home and profile screens,
/// so the bar stays put as the citizen moves between them.
class NsBottomNav extends StatelessWidget {
  const NsBottomNav({
    super.key,
    required this.activeIndex,
    required this.onSelect,
  });

  /// 0 Home, 1 Feed, 2 Map, 3 Profile.
  final int activeIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final viewModel = NsBottomNavViewModel(
      strings: context.l10n,
      activeIndex: activeIndex,
    );
    final items = viewModel.items;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            color: tokens.surface.withValues(alpha: isDark ? 0.78 : 0.82),
            border: Border(
              top: BorderSide(
                color: tokens.hairline.withValues(alpha: 0.9),
                width: 0.7,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(top: 7, bottom: 2),
              child: Row(
                children: [
                  for (var index = 0; index < items.length; index++)
                    _NavItem(
                      data: items[index],
                      active: viewModel.isActive(index),
                      onTap: () {
                        if (viewModel.isActive(index)) return;
                        HapticFeedback.selectionClick();
                        onSelect(index);
                      },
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

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.data,
    required this.active,
    required this.onTap,
  });

  final NsBottomNavItem data;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The bright accent is too light for a 10.5px label on the cream bar, so
    // light mode uses the deeper lime that still clears 4.5:1.
    final activeColor = isDark ? tokens.accentText : tokens.primaryStrong;
    final color = active ? activeColor : tokens.muted;

    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        label: data.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: active ? 1.04 : 1.0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    active ? data.activeIcon : data.icon,
                    size: 23,
                    color: color,
                  ),
                ),
                const SizedBox(height: 3),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  style: DefaultTextStyle.of(context).style.copyWith(
                    fontSize: 10.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                    letterSpacing: -0.1,
                  ),
                  child: Text(
                    data.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
