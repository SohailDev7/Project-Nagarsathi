import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../features/admin/view_models/category_management_view_model.dart';
import '../../l10n/app_strings.dart';
import '../../models/issue_category.dart';
import '../../services/category_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ns_back_button.dart';
import '../../widgets/ns_background.dart';
import '../../widgets/ns_card.dart';
import '../../widgets/ns_chip.dart';
import '../../widgets/ns_outline_button.dart';
import '../../widgets/ns_primary_button.dart';
import '../../widgets/ns_text_field.dart';

/// Super-admin console: the issue-category catalogue.
///
/// Adding, renaming and deactivating a category writes `config/categories`,
/// which every citizen client listens to, so the change reaches open apps
/// immediately. Report routing keeps using the category's ward desk.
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
  ) async {
    final strings = context.l10n;
    final enController = TextEditingController();
    final neController = TextEditingController();
    var desk = issueCategoryDesks.first;
    var iconName = IssueCategoryIcons.reportProblem;

    final created = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(strings.categoryAdd),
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
                  initialValue: desk,
                  decoration: InputDecoration(labelText: strings.categoryDesk),
                  items: [
                    for (final item in issueCategoryDesks)
                      DropdownMenuItem(
                        value: item,
                        child: Text(issueCategoryDeskLabel(item)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => desk = value);
                  },
                ),
                const SizedBox(height: 12),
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
        title: Text(strings.categoryRename),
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
              Row(
                children: [
                  const NsBackButton(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      strings.categoryManagementTitle,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: tokens.heading,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  NsChip(
                    label: '${vm.activeCount}/${categories.length}',
                    compact: true,
                    tone: NsChipTone.green,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                strings.categoryManagementSubtitle,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 16),
              NsPrimaryButton(
                label: strings.categoryAdd,
                icon: Icons.add_rounded,
                isLoading: vm.busy,
                onPressed: vm.busy ? null : () => _add(context, vm),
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
              if (categories.isEmpty)
                Text(
                  strings.categoryNoItems,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              for (final category in categories) ...[
                _CategoryTile(
                  category: category,
                  busy: vm.busy,
                  onRename: () => _rename(context, vm, category),
                  onActiveChanged: (active) => vm.setActive(category, active),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 10),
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      radius: 18,
      depth: 3,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: category.active ? tokens.mint : tokens.surfaceSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              category.icon,
              size: 19,
              color: category.active ? tokens.accentText : tokens.muted,
            ),
          ),
          const SizedBox(width: 12),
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
                      '${issueCategoryDeskLabel(category.desk)} · ${category.key}',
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
            tooltip: strings.categoryRename,
            icon: Icon(
              Icons.edit_outlined,
              size: 18,
              color: tokens.muted,
            ),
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
