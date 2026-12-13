import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../viewmodel/category_management_view_model.dart';
import '../constants/app_strings.dart';
import '../model/issue_category.dart';
import '../repo/category_service.dart';
import '../constants/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_text_field.dart';

/// Super-admin console: the two-level issue-category catalogue.
///
/// Categories are ward desks (Roads, Sanitation, …) and each one holds its
/// subcategories. Adding, renaming and deactivating a subcategory writes
/// `config/categories`, which every citizen client listens to, so the change
/// reaches open apps immediately. Turning a group off hides all of its
/// subcategories from citizens; report routing keeps using the parent desk.
class CategoryManagementScreen extends StatelessWidget {
  const CategoryManagementScreen({super.key, this.service});

  static const routeName = '/admin/categories';

  final CategoryService? service;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return ChangeNotifierProvider<CategoryManagementViewModel>(
      create: (_) => CategoryManagementViewModel(service: service)
        ..start(
          savedMessage: strings.categorySaved,
          saveFailedMessage: strings.categorySaveFailed,
        ),
      child: const _CategoryManagementView(),
    );
  }
}

class _CategoryManagementView extends StatelessWidget {
  const _CategoryManagementView();

  Future<void> _add(
    BuildContext context,
    CategoryManagementViewModel vm,
    String desk,
  ) async {
    final strings = context.l10n;
    final enController = TextEditingController();
    final neController = TextEditingController();
    var iconName = IssueCategoryIcons.reportProblem;

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(
            '${strings.categoryAddSubcategory} · '
            '${strings.languageCode == 'ne' ? issueCategoryDeskLabelNepali(desk) : issueCategoryDeskLabel(desk)}',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NsTextField(
                  controller: enController,
                  label: strings.categoryNameEn,
                  hint: strings.categoryNameEn,
                  icon: Icons.label_outline_rounded,
                ),
                const SizedBox(height: 12),
                NsTextField(
                  controller: neController,
                  label: strings.categoryNameNe,
                  hint: strings.categoryNameNe,
                  icon: Icons.translate_rounded,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: iconName,
                  decoration: InputDecoration(labelText: strings.categoryIcon),
                  items: [
                    for (final item in IssueCategoryIcons.all)
                      DropdownMenuItem(
                        value: item,
                        child: Row(
                          children: [
                            Icon(IssueCategoryIcons.resolve(item), size: 18),
                            const SizedBox(width: 8),
                            Text(item.replaceAll('_', ' ')),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => iconName = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.save),
            ),
          ],
        ),
      ),
    );

    if (created != true) return;
    await vm.add(
      enLabel: enController.text,
      neLabel: neController.text,
      desk: desk,
      iconName: iconName,
    );
  }

  Future<void> _rename(
    BuildContext context,
    CategoryManagementViewModel vm,
    IssueCategory category,
  ) async {
    final strings = context.l10n;
    final enController = TextEditingController(
      text: category.enLabel ?? category.labelFor(language: 'en'),
    );
    final neController = TextEditingController(
      text: category.neLabel ?? category.labelFor(language: 'ne'),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.categoryRenameSubcategory),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            NsTextField(
              controller: enController,
              label: strings.categoryNameEn,
              hint: strings.categoryNameEn,
            ),
            const SizedBox(height: 12),
            NsTextField(
              controller: neController,
              label: strings.categoryNameNe,
              hint: strings.categoryNameNe,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.save),
          ),
        ],
      ),
    );

    if (saved != true) return;
    await vm.rename(
      category,
      enLabel: enController.text,
      neLabel: neController.text,
    );
  }

  Future<void> _reset(
    BuildContext context,
    CategoryManagementViewModel vm,
  ) async {
    final strings = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.categoryReset),
        content: Text(strings.categoryResetConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(strings.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await vm.resetToBuiltIns();
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final vm = context.watch<CategoryManagementViewModel>();
    final categories = vm.categories;

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              const Row(children: [NsBackButton()]),
              const SizedBox(height: 10),
              NsIosLargeTitle(
                title: strings.categoryManagementTitle,
                subtitle: strings.categoryManagementSubtitle,
                trailing: NsChip(
                  label: '${vm.activeCount}/${categories.length}',
                  compact: true,
                  tone: NsChipTone.green,
                ),
              ),
              if (vm.message != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      vm.messageIsError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 17,
                      color: vm.messageIsError
                          ? Theme.of(context).colorScheme.error
                          : AppColors.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        vm.message!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              for (final desk in issueCategoryDesks) ...[
                _DeskGroup(
                  desk: desk,
                  categories: vm.forDesk(desk),
                  busy: vm.busy,
                  onAdd: () => _add(context, vm, desk),
                  onRename: (category) => _rename(context, vm, category),
                  onCategoryActiveChanged: (category, active) =>
                      vm.setActive(category, active),
                  onGroupActiveChanged: (active) =>
                      vm.setParentActive(desk, active),
                ),
                const SizedBox(height: 14),
              ],
              const SizedBox(height: 4),
              NsOutlineButton(
                label: strings.categoryReset,
                icon: Icons.restore_rounded,
                onPressed: vm.busy ? null : () => _reset(context, vm),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One parent group: its desk, a switch for the whole group, its subcategory
/// rows and an add button.
class _DeskGroup extends StatelessWidget {
  const _DeskGroup({
    required this.desk,
    required this.categories,
    required this.busy,
    required this.onAdd,
    required this.onRename,
    required this.onCategoryActiveChanged,
    required this.onGroupActiveChanged,
  });

  final String desk;
  final List<IssueCategory> categories;
  final bool busy;
  final VoidCallback onAdd;
  final ValueChanged<IssueCategory> onRename;
  final void Function(IssueCategory category, bool active)
  onCategoryActiveChanged;
  final ValueChanged<bool> onGroupActiveChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final activeCount = categories.where((item) => item.active).length;
    final groupActive = activeCount > 0;

    return NsCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      radius: 20,
      depth: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: groupActive ? tokens.mint : tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  issueCategoryDeskIcon(desk),
                  size: 19,
                  color: groupActive ? tokens.accentText : tokens.muted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.languageCode == 'ne'
                          ? issueCategoryDeskLabelNepali(desk)
                          : issueCategoryDeskLabel(desk),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: groupActive ? tokens.heading : tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$activeCount/${categories.length} '
                      '${strings.categorySubcategories.toLowerCase()}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: groupActive,
                onChanged: busy ? null : onGroupActiveChanged,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (categories.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                strings.categoryNoSubcategories,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
            )
          else
            for (final category in categories)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _CategoryTile(
                  category: category,
                  busy: busy,
                  onRename: () => onRename(category),
                  onActiveChanged: (active) =>
                      onCategoryActiveChanged(category, active),
                ),
              ),
          const SizedBox(height: 2),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : onAdd,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: Text(
                strings.categoryAddSubcategory,
                style: const TextStyle(fontSize: 12.5),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.category,
    required this.busy,
    required this.onRename,
    required this.onActiveChanged,
  });

  final IssueCategory category;
  final bool busy;
  final VoidCallback onRename;
  final ValueChanged<bool> onActiveChanged;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return NsCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      radius: 16,
      depth: 1,
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: category.active ? tokens.mint : tokens.surfaceSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              category.icon,
              size: 17,
              color: category.active ? tokens.accentText : tokens.muted,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.label(strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: category.active ? tokens.heading : tokens.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Text(
                      category.key,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    if (category.builtIn) ...[
                      const SizedBox(width: 6),
                      NsChip(
                        label: strings.categoryBuiltIn,
                        compact: true,
                        tone: NsChipTone.muted,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: busy ? null : onRename,
            tooltip: strings.categoryRenameSubcategory,
            icon: Icon(Icons.edit_outlined, size: 18, color: tokens.muted),
          ),
          Switch(
            value: category.active,
            onChanged: busy ? null : onActiveChanged,
          ),
        ],
      ),
    );
  }
}
