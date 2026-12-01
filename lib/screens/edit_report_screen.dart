import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../services/category_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';

/// Edits a report the ward has not accepted yet.
///
/// Category, photo and description can change; [ReportService.editReport]
/// records the revision and its timestamp on the report document.
class EditReportScreen extends StatefulWidget {
  const EditReportScreen({
    super.key,
    required this.report,
    this.reportService,
    this.imagePicker,
  });

  final SubmittedReport report;

  /// Overridable for tests.
  final ReportService? reportService;

  /// Overridable for tests so the picker plugin is not needed.
  final ImagePicker? imagePicker;

  @override
  State<EditReportScreen> createState() => _EditReportScreenState();
}

class _EditReportScreenState extends State<EditReportScreen> {
  static const _maxPhotoBytes = 8 * 1024 * 1024;

  late final ReportService _service;
  late final TextEditingController _description;
  late IssueCategory _category;
  Uint8List? _photo;
  bool _saving = false;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _service = widget.reportService ?? ReportService.instance;
    _category = widget.report.category;
    _description = TextEditingController(text: widget.report.description);
    CategoryService.instance.ensureLoaded().whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  bool get _descriptionValid =>
      _description.text.trim().length >= ReportDraft.minDescriptionLength;

  bool get _hasPhoto =>
      _photo != null ||
      (widget.report.photoUrl?.isNotEmpty ?? false) ||
      (widget.report.thumbnailUrl?.isNotEmpty ?? false);

  bool get _dirty =>
      _photo != null ||
      _category != widget.report.category ||
      _description.text.trim() != widget.report.description.trim();

  bool get _canSave => _dirty && _descriptionValid && _hasPhoto && !_saving;

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.l10n.reportChangePhoto,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: NsColors.of(context).heading,
                ),
              ),
              const SizedBox(height: 14),
              _PhotoSourceTile(
                icon: Icons.photo_camera_rounded,
                label: context.l10n.reportPhotoCamera,
                onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
              ),
              const SizedBox(height: 10),
              _PhotoSourceTile(
                icon: Icons.photo_library_rounded,
                label: context.l10n.reportPhotoGallery,
                onTap: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;

    try {
      final picked = await (widget.imagePicker ?? ImagePicker()).pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      if (bytes.isEmpty || bytes.length > _maxPhotoBytes) {
        _showMessage(context.l10n.reportPhotoTooLarge);
        return;
      }
      setState(() => _photo = bytes);
    } catch (_) {
      if (mounted) _showMessage(context.l10n.reportPhotoFailed);
    }
  }

  Future<void> _save() async {
    if (!_canSave) {
      setState(() => _showErrors = true);
      return;
    }
    setState(() => _saving = true);
    try {
      await _service.editReport(
        id: widget.report.id,
        category: _category,
        description: _description.text,
        newPhotoBytes: _photo,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ReportLockedException {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(context.l10n.reportLockedHint);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(context.l10n.reportEditFailed);
    }
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 20, 4),
                child: Row(
                  children: [
                    const NsBackButton(),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        strings.reportEditTitle,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: tokens.heading,
                          letterSpacing: -0.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            strings.reportEditHelp,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.4,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            strings.reportSelectCategoryTitle,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final category
                                  in CategoryService.instance.active)
                                _CategoryChip(
                                  key: Key('edit-category-${category.key}'),
                                  category: category,
                                  label: category.label(strings),
                                  selected: _category.key == category.key,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _category = category);
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          Text(
                            strings.reportPhotoLabel,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: SizedBox(
                              height: 180,
                              width: double.infinity,
                              child: _photo != null
                                  ? Image.memory(
                                      _photo!,
                                      key: const Key('edit-report-photo'),
                                      fit: BoxFit.cover,
                                    )
                                  : _RemotePhoto(
                                      url:
                                          widget.report.photoUrl ??
                                          widget.report.thumbnailUrl,
                                      fallbackIcon: _category.icon,
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          NsOutlineButton(
                            key: const Key('edit-report-change-photo'),
                            label: strings.reportChangePhoto,
                            icon: Icons.swap_horiz_rounded,
                            height: 44,
                            onPressed: _pickPhoto,
                          ),
                          if (_showErrors && !_hasPhoto) ...[
                            const SizedBox(height: 6),
                            Text(
                              strings.reportPhotoMissing,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          Text(
                            strings.reportDetailsLabel,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            key: const Key('edit-report-description'),
                            controller: _description,
                            maxLength: ReportDraft.maxDescriptionLength,
                            maxLines: 6,
                            minLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.45,
                              fontWeight: FontWeight.w600,
                              color: tokens.ink,
                            ),
                            decoration: InputDecoration(
                              hintText: strings.reportDetailsHint,
                              counterStyle: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: tokens.muted,
                              ),
                              errorText: _showErrors && !_descriptionValid
                                  ? strings.reportDetailsTooShort
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            strings.reportMandatoryHint,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 430),
                    child: NsPrimaryButton(
                      key: const Key('edit-report-save'),
                      label: strings.save,
                      icon: Icons.check_rounded,
                      isLoading: _saving,
                      onPressed: _canSave ? _save : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    super.key,
    required this.category,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IssueCategory category;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? tokens.mint : tokens.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? scheme.primary : tokens.border,
              width: selected ? 2 : 1.2,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                category.icon,
                size: 16,
                color: selected ? tokens.accentText : tokens.heading,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemotePhoto extends StatelessWidget {
  const _RemotePhoto({required this.url, required this.fallbackIcon});

  final String? url;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final source = url;
    if (source == null || source.isEmpty) {
      return Container(
        color: tokens.surfaceSoft,
        child: Icon(fallbackIcon, size: 42, color: tokens.heading),
      );
    }
    return Image.network(
      source,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(
        color: tokens.surfaceSoft,
        child: Icon(fallbackIcon, size: 42, color: tokens.heading),
      ),
    );
  }
}

class _PhotoSourceTile extends StatelessWidget {
  const _PhotoSourceTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: tokens.surfaceSoft,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border, width: 1.2),
          ),
          child: Row(
            children: [
              Icon(icon, size: 19, color: tokens.heading),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}
