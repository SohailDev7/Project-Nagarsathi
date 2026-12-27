import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';

/// A compact upvote arrow shared by the feed detail, map and ward cards
/// (US-34). The count comes from the report, and the parent owns the toggle.
class NsUpvoteButton extends StatelessWidget {
  const NsUpvoteButton({
    super.key,
    required this.count,
    required this.upvoted,
    required this.onTap,
    this.compact = false,
    this.denseGlass = false,
  });

  final int count;
  final bool upvoted;
  final VoidCallback onTap;
  final bool compact;

  /// White text and translucent chip for the story card over a dark photo.
  final bool denseGlass;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return _NsVoteArrow(
      count: count,
      active: upvoted,
      onTap: onTap,
      compact: compact,
      denseGlass: denseGlass,
      icon: Icons.arrow_upward_rounded,
      activeColor: denseGlass
          ? const Color(0xFF7EE08B)
          : NsColors.of(context).accentText,
      tooltip: upvoted ? strings.feedRemoveUpvote : strings.feedUpvote,
      label: upvoted ? strings.feedRemoveUpvote : strings.feedUpvote,
      value: strings.feedUpvotesCount(count),
    );
  }
}

/// The matching downward arrow for a downvote (US-34). Downvotes never affect
/// the upvote count or ward priority.
class NsDownvoteButton extends StatelessWidget {
  const NsDownvoteButton({
    super.key,
    required this.count,
    required this.downvoted,
    required this.onTap,
    this.compact = false,
    this.denseGlass = false,
  });

  final int count;
  final bool downvoted;
  final VoidCallback onTap;
  final bool compact;
  final bool denseGlass;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return _NsVoteArrow(
      count: count,
      active: downvoted,
      onTap: onTap,
      compact: compact,
      denseGlass: denseGlass,
      icon: Icons.arrow_downward_rounded,
      activeColor: denseGlass
          ? const Color(0xFFFF8A80)
          : const Color(0xFFD64545),
      tooltip: downvoted ? strings.feedRemoveDownvote : strings.feedDownvote,
      label: downvoted ? strings.feedRemoveDownvote : strings.feedDownvote,
      value: strings.feedDownvotesCount(count),
    );
  }
}

class _NsVoteArrow extends StatelessWidget {
  const _NsVoteArrow({
    required this.count,
    required this.active,
    required this.onTap,
    required this.compact,
    required this.denseGlass,
    required this.icon,
    required this.activeColor,
    required this.tooltip,
    required this.label,
    required this.value,
  });

  final int count;
  final bool active;
  final VoidCallback onTap;
  final bool compact;
  final bool denseGlass;
  final IconData icon;
  final Color activeColor;
  final String tooltip;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final iconSize = compact ? 14.0 : 18.0;
    final foreground = denseGlass
        ? Colors.white
        : (active ? activeColor : tokens.muted);

    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        value: value,
        child: Material(
          color: Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: compact ? 0 : 44,
                minHeight: compact ? 0 : 44,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 7 : 10,
                  vertical: compact ? 5 : 0,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: iconSize, color: foreground),
                    const SizedBox(width: 5),
                    Text(
                      '$count',
                      style: TextStyle(
                        fontSize: compact ? 11.5 : 13,
                        fontWeight: FontWeight.w700,
                        color: denseGlass
                            ? Colors.white
                            : (active ? activeColor : tokens.heading),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
