import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';

/// iOS-style grouped shell for auth screens.
///
/// A light grey backdrop, a flat top bar, the Sathi hero, then the form
/// content laid out on the grey canvas with white grouped cards.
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

    return Scaffold(
      backgroundColor: staff ? tokens.staffBackground : tokens.background,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal = constraints.maxWidth < 380 ? 16.0 : 20.0;
            final contentWidth = math.min(
              maxWidth,
              math.max(0.0, constraints.maxWidth - horizontal * 2),
            );

            return Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 4),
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
                        minHeight: math.max(0, constraints.maxHeight - 56),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              horizontal,
                              8,
                              horizontal,
                              0,
                            ),
                            child: Center(
                              child: SizedBox(width: contentWidth, child: hero),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              horizontal,
                              14,
                              horizontal,
                              MediaQuery.paddingOf(context).bottom + 28,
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
    );
  }
}
