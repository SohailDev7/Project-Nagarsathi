import 'package:material_ui/material_ui.dart';

import 'ns_background.dart';
import 'view_models/ns_auth_scaffold_view_model.dart';

/// Compact single-viewport shell for every auth screen.
///
/// The top bar stays pinned so navigation and preferences are always reachable
/// without scrolling. Uses keyboard-aware smooth scrolling so opening the soft
/// keyboard never jumps or clips form controls.
class NsAuthScaffold extends StatelessWidget {
  const NsAuthScaffold({
    super.key,
    required this.child,
    this.topBar,
    this.bottom,
    this.staff = false,
    this.ambientGlow = true,
    this.maxWidth = 430,
    this.centerContent = false,
  });

  final Widget child;
  final Widget? topBar;
  final Widget? bottom;
  final bool staff;
  final bool ambientGlow;
  final double maxWidth;

  /// Centres short forms in the space under the top bar instead of leaving a
  /// tall empty gap at the bottom of the screen.
  final bool centerContent;

  @override
  Widget build(BuildContext context) {
    final viewModel = NsAuthScaffoldViewModel(maxWidth: maxWidth);

    return Scaffold(
      body: NsBackground(
        staff: staff,
        ambientGlow: ambientGlow,
        child: SafeArea(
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
                  if (topBar != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        10,
                        horizontal,
                        4,
                      ),
                      child: SizedBox(width: contentWidth, child: topBar),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, body) {
                        return SingleChildScrollView(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: EdgeInsets.fromLTRB(
                            horizontal,
                            10,
                            horizontal,
                            24,
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: centerContent
                                  ? viewModel.centeredMinHeight(body.maxHeight)
                                  : 0,
                            ),
                            child: Center(
                              child: SizedBox(
                                width: contentWidth,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [child],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (bottom != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        4,
                        horizontal,
                        14,
                      ),
                      child: SizedBox(width: contentWidth, child: bottom),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
