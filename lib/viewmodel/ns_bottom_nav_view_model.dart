import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';

/// One item in the floating bottom navigation.
class NsBottomNavItem {
  const NsBottomNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// Builds the Home / Feed / Map / Profile navigation data.
class NsBottomNavViewModel {
  NsBottomNavViewModel({required this.strings, required this.activeIndex});

  final AppStrings strings;
  final int activeIndex;

  bool isActive(int index) => index == activeIndex;

  List<NsBottomNavItem> get items => [
    NsBottomNavItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: strings.navHome,
    ),
    NsBottomNavItem(
      icon: Icons.dynamic_feed_outlined,
      activeIcon: Icons.dynamic_feed_rounded,
      label: strings.navFeed,
    ),
    NsBottomNavItem(
      icon: Icons.map_outlined,
      activeIcon: Icons.map_rounded,
      label: strings.navMap,
    ),
    NsBottomNavItem(
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      label: strings.navProfile,
    ),
  ];
}
