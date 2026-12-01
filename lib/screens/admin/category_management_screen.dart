import 'package:material_ui/material_ui.dart';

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
class CategoryManagementScreen extends StatefulWidget {
  const CategoryManagementScreen({super.key, this.service});

  static const routeName = '/admin/categories';

  final CategoryService? service;

  @override
  State<CategoryManagementScreen> createState() =>
      _CategoryManagementScreenState();
}

class _CategoryManagementScreenState extends State<CategoryManagementScreen> {
  late final CategoryService _service;
  bool _busy = false;
  String? _message;
  bool _messageIsError = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? CategoryService.instance;
    _load();
  }

  Future<void> _load() async {
    await _service.load();
    if (mounted) setState(() {});
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    final strings = context.l10n;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        setState(() {});
        _showMessage(strings.categorySaved);
      }
    } on CategoryException catch (error) {
      _showMessage(error.message, isError: true);
    } catch (_) {
      _showMessage(strings.categorySaveFailed, isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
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
    await _run(
      () => _service.add(
        enLabel: enController.text,
        neLabel: neController.text,
        desk: desk,
        iconName: iconName,
      ),
    );
  }

  Future<void> _rename(IssueCategory category) async {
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
    await _run(
      () => _service.rename(
        category,
        enLabel: enController.text,
        neLabel: neController.text,
      ),
    );
  }

  Future<void> _reset() async {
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
    await _run(_service.resetToBuiltIns);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final categories = _service.catalog.value;
    final activeCount =
        categories.where((category) => category.active).length;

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
                    label: '$activeCount/${categories.length}',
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
                isLoading: _busy,
                onPressed: _busy ? null : _add,
              ),
              if (_message != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      _messageIsError
                          ? Icons.error_outline_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 17,
                      color: _messageIsError
                          ? Theme.of(context).colorScheme.error
                          : AppColors.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        _message!,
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
                  busy: _busy,
                  onRename: () => _rename(category),
                  onActiveChanged: (active) => _run(
                    () => _service.setActive(category, active),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 10),
              NsOutlineButton(
                label: strings.categoryReset,
                icon: Icons.restore_rounded,
                onPressed: _busy ? null : _reset,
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
