import 'package:material_ui/material_ui.dart';

/// Exposes the selected style for each segment.
class NsSegmentedControlViewModel {
  const NsSegmentedControlViewModel({
    required this.segments,
    required this.selectedIndex,
  });

  final List<String> segments;
  final int selectedIndex;

  bool isSelected(int index) => index == selectedIndex;

  FontWeight weightFor(int index) =>
      isSelected(index) ? FontWeight.w700 : FontWeight.w500;
}
