import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../viewmodel/ns_split_hero_scaffold_view_model.dart';

/// Bold full-bleed split hero + overlapping rounded sheet shell for auth screens.
///
/// Renders a tinted gradient wash with a static 4% dot-grid texture behind
/// Sathi / brand hero content, meeting an overlapping rounded surface sheet.
class NsSplitHeroScaffold extends StatelessWidget {
  const NsSplitHeroScaffold({
    super.key,
    required this.topBar,
    required this.hero,
    required this.sheetChild,
    this.staff = false,
    this.maxWidth = 440,
  });

  final Widget topBar;
  final Widget hero;
  final Widget sheetChild;
  final bool staff;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final viewModel = NsSplitHeroScaffoldViewModel(
      staff: staff,
      maxWidth: maxWidth,
    );
    final palette = viewModel.resolve(tokens: tokens, isDark: isDark);

    return Scaffold(
      backgroundColor: palette.sheetColor,
      body: Stack(
        children: [
          // Full-bleed top hero backdrop extending cleanly behind the sheet lip.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 360,
            child: RepaintBoundary(
              child: DecoratedBox(
                decoration: BoxDecoration(gradient: palette.heroGradient),
                child: CustomPaint(
                  painter: _DotGridPainter(color: palette.dotColor),
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final horizontal = viewModel.horizontalPadding(
                  constraints.maxWidth,
                );
                final contentWidth = viewModel.contentWidth(
                  availableWidth: constraints.maxWidth,
                  horizontal: horizontal,
                );

                return Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        10,
                        horizontal,
                        4,
                      ),
                      child: Center(
                        child: SizedBox(width: contentWidth, child: topBar),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: viewModel.heroMinHeight(
                              constraints.maxHeight,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  horizontal,
                                  6,
                                  horizontal,
                                  0,
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: contentWidth,
                                    child: hero,
                                  ),
                                ),
                              ),
                              // Overlapping rounded sheet
                              Container(
                                width: double.infinity,
                                constraints: BoxConstraints(
                                  minHeight: viewModel.sheetMinHeight(
                                    constraints.maxHeight,
                                  ),
                                ),
                                decoration: BoxDecoration(
                                  color: palette.sheetColor,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(30),
                                  ),
                                  border: Border(
                                    top: BorderSide(
                                      color: palette.sheetBorder,
                                      width: 1.2,
                                    ),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: palette.sheetShadow,
                                      blurRadius: 20,
                                      offset: const Offset(0, -6),
                                    ),
                                  ],
                                ),
                                padding: EdgeInsets.fromLTRB(
                                  horizontal,
                                  22,
                                  horizontal,
                                  MediaQuery.paddingOf(context).bottom + 24,
                                ),
                                child: Center(
                                  child: SizedBox(
                                    width: contentWidth,
                                    child: sheetChild,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DotGridPainter extends CustomPainter {
  const _DotGridPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const spacing = 22.0;
    for (double y = 12; y < size.height; y += spacing) {
      for (double x = 12; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 1.35, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter oldDelegate) =>
      oldDelegate.color != color;
}
