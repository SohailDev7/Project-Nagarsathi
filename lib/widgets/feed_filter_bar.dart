import 'package:material_ui/material_ui.dart';

import '../viewmodel/feed_view_model.dart';
import '../constants/app_strings.dart';
import '../model/issue_category.dart';
import '../model/municipality.dart';
import '../repo/category_service.dart';
import '../constants/app_theme.dart';

/// Area switch plus the narrowing chips. Sits straight on the grouped canvas,
/// the way iOS puts a segmented control above a scrolling list.
class FeedFilterBar extends StatelessWidget {
  const FeedFilterBar({
    super.key,
    required this.selected,
    required this.myWardOnly,
    required this.showMyWard,
    required this.wardNumber,
    required this.nearMe,
    required this.savedOnly,
    required this.category,
    this.desk,
    required this.hasActiveFilters,
    required this.onSelect,
    required this.onToggleMyWard,
    required this.onToggleNearMe,
    required this.onToggleSaved,
    required this.onOpenCategories,
    required this.onClear,
  });

  final FeedFilter selected;
  final bool myWardOnly;
  final bool showMyWard;
  final int? wardNumber;
  final bool nearMe;
  final bool savedOnly;
  final IssueCategory? category;

  /// Parent group filter, used when no subcategory is picked.
  final String? desk;
  final bool hasActiveFilters;
  final ValueChanged<FeedFilter> onSelect;
  final VoidCallback onToggleMyWard;
  final VoidCallback onToggleNearMe;
  final VoidCallback onToggleSaved;
  final VoidCallback onOpenCategories;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final wardLabel = wardNumber == null
        ? strings.feedFilterMyWard
        : '${strings.feedFilterMyWard} $wardNumber';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _AreaSegmentedControl(
                  selected: selected,
                  onSelected: onSelect,
                ),
              ),
              if (hasActiveFilters) ...[
                const SizedBox(width: 8),
                _ClearFilterButton(onTap: onClear),
              ],
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              children: [
                if (showMyWard) ...[
                  FeedFilterChip(
                    icon: Icons.home_rounded,
                    label: wardLabel,
                    active: myWardOnly,
                    onTap: onToggleMyWard,
                  ),
                  const SizedBox(width: 8),
                ],
                FeedFilterChip(
                  icon: Icons.near_me_rounded,
                  label: strings.feedNearMe,
                  active: nearMe,
                  onTap: onToggleNearMe,
                ),
                const SizedBox(width: 8),
                FeedFilterChip(
                  icon:
                      category?.icon ??
                      (desk != null
                          ? issueCategoryDeskIcon(desk!)
                          : Icons.grid_view_rounded),
                  label:
                      category?.label(strings) ??
                      (desk != null
                          ? (strings.languageCode == 'ne'
                                ? issueCategoryDeskLabelNepali(desk!)
                                : issueCategoryDeskLabel(desk!))
                          : strings.feedCategoryFilter),
                  active: category != null || desk != null,
                  trailing: Icons.expand_more_rounded,
                  onTap: onOpenCategories,
                ),
                const SizedBox(width: 8),
                FeedFilterChip(
                  icon: savedOnly
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  label: 'Saved',
                  active: savedOnly,
                  onTap: onToggleSaved,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Three-way area switch with a sliding white thumb on a grouped track.
class _AreaSegmentedControl extends StatelessWidget {
  const _AreaSegmentedControl({
    required this.selected,
    required this.onSelected,
  });

  final FeedFilter selected;
  final ValueChanged<FeedFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final options = <(FeedFilter, String)>[
      (FeedFilter.all, strings.feedFilterAll),
      (FeedFilter.kmc, Municipality.kmc.code),
      (FeedFilter.lmc, Municipality.lmc.code),
    ];
    final found = options.indexWhere((option) => option.$1 == selected);
    final index = found < 0 ? 0 : found;
    final baseStyle = DefaultTextStyle.of(context).style;

    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / options.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: tabWidth * index,
                top: 0,
                bottom: 0,
                width: tabWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: tokens.surface,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: [
                      BoxShadow(
                        color: tokens.shadow.withValues(alpha: 0.08),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < options.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        label: options[i].$2,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          splashFactory: NoSplash.splashFactory,
                          highlightColor: Colors.transparent,
                          onTap: () => onSelected(options[i].$1),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: disableAnimations
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              style: baseStyle.copyWith(
                                fontSize: 13.5,
                                fontWeight: i == index
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: i == index
                                    ? tokens.heading
                                    : tokens.muted,
                                letterSpacing: -0.1,
                              ),
                              child: Text(options[i].$2),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Capsule chip with a 44pt hit region. Filled with the deep accent when on.
class FeedFilterChip extends StatelessWidget {
  const FeedFilterChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.trailing,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? trailing;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final foreground = active ? Colors.white : tokens.heading;
    final accent = active ? Colors.white : tokens.muted;

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: AnimatedContainer(
                duration: disableAnimations
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: active ? tokens.accentText : tokens.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? Colors.transparent : tokens.border,
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 15, color: accent),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        letterSpacing: -0.1,
                        color: foreground,
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 2),
                      Icon(trailing, size: 16, color: accent),
                    ],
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

/// Always-visible reset that never scrolls out of reach with the chips.
class _ClearFilterButton extends StatelessWidget {
  const _ClearFilterButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Tooltip(
      message: strings.feedClearFilters,
      child: Material(
        color: tokens.surface,
        shape: CircleBorder(
          side: BorderSide(color: tokens.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(
              Icons.filter_alt_off_rounded,
              size: 18,
              color: tokens.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The filter strip after it collapses while the citizen scrolls.
class FeedCollapsedFilterBar extends StatelessWidget {
  const FeedCollapsedFilterBar({
    super.key,
    required this.summary,
    required this.activeCount,
    required this.hasFilters,
    required this.onExpand,
    required this.onClear,
  });

  final String summary;
  final int activeCount;
  final bool hasFilters;
  final VoidCallback onExpand;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: tokens.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onExpand,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 4, 0),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 16, color: tokens.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                  if (activeCount > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentText,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$activeCount',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (hasFilters)
                    IconButton(
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      tooltip: strings.feedClearFilters,
                      onPressed: onClear,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: tokens.muted,
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: tokens.muted,
                    ),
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

/// iOS style search field: a soft rounded box with a magnifier.
class FeedSearchField extends StatelessWidget {
  const FeedSearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: tokens.surfaceSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: tokens.ink,
          ),
          decoration: InputDecoration(
            filled: false,
            hintText: strings.feedSearchHint,
            hintStyle: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: tokens.muted,
            ),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 19,
              color: tokens.muted,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 44,
            ),
            suffixIcon: controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: strings.feedSearchClear,
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    onPressed: onClear,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: tokens.muted,
                    ),
                  ),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      ),
    );
  }
}

/// Two-level category filter: pick a parent group, then narrow it to a
/// subcategory.
class CategoryFilterSheet extends StatefulWidget {
  const CategoryFilterSheet({
    super.key,
    required this.categories,
    required this.selectedKey,
    this.selectedDesk,
    required this.onSelected,
    required this.onSelectedDesk,
  });

  final List<IssueCategory> categories;
  final String? selectedKey;
  final String? selectedDesk;
  final ValueChanged<String?> onSelected;
  final ValueChanged<String?> onSelectedDesk;

  @override
  State<CategoryFilterSheet> createState() => _CategoryFilterSheetState();
}

class _CategoryFilterSheetState extends State<CategoryFilterSheet> {
  String? _desk;

  @override
  void initState() {
    super.initState();
    _desk = widget.selectedDesk;
    if (_desk == null && widget.selectedKey != null) {
      _desk = CategoryService.instance.resolve(widget.selectedKey).desk;
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final desks = <String>[
      for (final desk in issueCategoryDesks)
        if (widget.categories.any((item) => item.desk == desk)) desk,
    ];
    if (_desk != null && !desks.contains(_desk)) _desk = null;
    final subcategories = _desk == null
        ? const <IssueCategory>[]
        : [
            for (final category in widget.categories)
              if (category.desk == _desk) category,
          ];

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.66,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.feedCategoryFilter,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FeedFilterChip(
                    icon: Icons.grid_view_rounded,
                    label: strings.feedAllCategories,
                    active: widget.selectedKey == null && _desk == null,
                    onTap: () {
                      widget.onSelectedDesk(null);
                      widget.onSelected(null);
                    },
                  ),
                  for (final desk in desks)
                    FeedFilterChip(
                      icon: issueCategoryDeskIcon(desk),
                      label: strings.languageCode == 'ne'
                          ? issueCategoryDeskLabelNepali(desk)
                          : issueCategoryDeskLabel(desk),
                      active: _desk == desk && widget.selectedKey == null,
                      onTap: () {
                        setState(() => _desk = desk);
                        widget.onSelectedDesk(desk);
                      },
                    ),
                ],
              ),
              if (subcategories.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  strings.categorySubcategories,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                    color: tokens.muted,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final category in subcategories)
                      FeedFilterChip(
                        icon: category.icon,
                        label: category.label(strings),
                        active: category.key == widget.selectedKey,
                        onTap: () => widget.onSelected(category.key),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
