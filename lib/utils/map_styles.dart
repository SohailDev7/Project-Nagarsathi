import 'package:material_ui/material_ui.dart';

/// Basemap styles shared by the citizen map and the report location picker.
///
/// OpenFreeMap's colourful Bright style keeps labels readable in light mode and
/// MapToolkit's Dark style keeps the same contrast at night.
abstract final class MapStyles {
  static const bright = 'https://tiles.openfreemap.org/styles/bright';
  static const dark = 'https://styles.maptoolkit.org/dark.json';

  /// The style URL that matches the app theme.
  static String forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : bright;
}
