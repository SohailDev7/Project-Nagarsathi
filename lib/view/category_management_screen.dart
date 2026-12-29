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
          title: Text(strings.categoryAddSubcategory),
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
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Row(
                    children: [
                      NsBackButton(
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.categoryManagementTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: tokens.heading,
                              ),
                            ),
                            Text(
                              '${vm.activeCount} of ${categories.length} active',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: vm.busy
                            ? null
                            : () => _add(context, vm, 'general'),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(strings.categoryAddSubcategory),
                      ),
                    ],
                  ),
                  if (vm.message != null) ...[
                    const SizedBox(height: 8),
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
                              fontWeight: FontWeight.w600,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  NsIosGroup(
                    children: [
                      for (final category in categories)
                        NsIosRow(
                          icon: category.icon,
                          title: category.label(strings),
                          subtitle: category.builtIn
                              ? '${category.key} · ${strings.categoryBuiltIn}'
                              : category.key,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                onPressed: vm.busy
                                    ? null
                                    : () => _rename(context, vm, category),
                                tooltip: strings.categoryRenameSubcategory,
                                icon: Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: tokens.muted,
                                ),
                              ),
                              Switch(
                                value: category.active,
                                onChanged: vm.busy
                                    ? null
                                    : (active) =>
                                          vm.setActive(category, active),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  NsOutlineButton(
                    label: strings.categoryReset,
                    icon: Icons.restore_rounded,
                    onPressed: vm.busy ? null : () => _reset(context, vm),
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
