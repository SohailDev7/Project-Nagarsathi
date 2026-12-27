import 'package:picons/picons.dart';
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
      icon: PiconsFill.house,
      activeIcon: PiconsFill.house,
      label: strings.navHome,
    ),
    NsBottomNavItem(
      icon: PiconsFill.newspaper,
      activeIcon: PiconsFill.newspaper,
      label: strings.navFeed,
    ),
    NsBottomNavItem(
      icon: PiconsFill.mapTrifold,
      activeIcon: PiconsFill.mapTrifold,
      label: strings.navMap,
    ),
    NsBottomNavItem(
      icon: PiconsFill.user,
      activeIcon: PiconsFill.user,
      label: strings.navProfile,
    ),
  ];
}
