import 'package:material_ui/material_ui.dart';

import '../../theme/app_theme.dart';

/// Exposes the staff-portal accent colour.
class NsStaffPortalLinkViewModel {
  const NsStaffPortalLinkViewModel();

  Color iconColor(NsColors tokens) => tokens.accentBright;
}

/// Computes the staff badge's compact metrics.
class NsStaffBadgeViewModel {
  const NsStaffBadgeViewModel({required this.compact});

  final bool compact;

  double get horizontalPadding => compact ? 9 : 12;

  double get verticalPadding => compact ? 5 : 7;

  double get iconSize => compact ? 13 : 15;

  double get fontSize => compact ? 9.5 : 11;
}
