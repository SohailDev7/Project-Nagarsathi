import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../repo/report_service.dart';
import '../viewmodel/reopen_report_view_model.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_process_splash.dart';

/// Lets the citizen re-open a resolved report within its re-open window
/// (US-41). A fresh photo and an explanation are required.
class ReopenReportScreen extends StatelessWidget {
  const ReopenReportScreen({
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
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ReopenReportViewModel>(
      create: (_) => ReopenReportViewModel(
        report: report,
        reportService: reportService,
        imagePicker: imagePicker,
      ),
      child: const _ReopenReportView(),
    );
  }
}

class _ReopenReportView extends StatelessWidget {
  const _ReopenReportView();

  Future<void> _pickPhoto(
    BuildContext context,
    ReopenReportViewModel vm,
  ) async {
    final strings = context.l10n;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.reportReopenPhotoLabel,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: NsColors.of(context).heading,
                ),
              ),
              const SizedBox(height: 14),
              _PhotoSourceTile(
                icon: Icons.photo_camera_rounded,
                label: strings.reportPhotoCamera,
                onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
              ),
              const SizedBox(height: 10),
              _PhotoSourceTile(
                icon: Icons.photo_library_rounded,
                label: strings.reportPhotoGallery,
                onTap: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !context.mounted) return;

    final status = await vm.pickPhoto(source);
    if (!context.mounted) return;
    switch (status) {
      case ReopenPhotoStatus.picked:
      case ReopenPhotoStatus.cancelled:
        break;
      case ReopenPhotoStatus.tooLarge:
        _showMessage(context, strings.reportPhotoTooLarge);
      case ReopenPhotoStatus.failed:
        _showMessage(context, strings.reportPhotoFailed);
    }
  }

  Future<void> _submit(BuildContext context, ReopenReportViewModel vm) async {
    final status = await vm.submit();
    if (!context.mounted) return;
    switch (status) {
      case ReopenSaveStatus.saved:
        Navigator.of(context).pop(true);
      case ReopenSaveStatus.invalid:
        break;
      case ReopenSaveStatus.expired:
        _showMessage(
          context,
          vm.errorMessage ?? context.l10n.reportReopenExpired,
        );
      case ReopenSaveStatus.failed:
        _showMessage(
          context,
          vm.errorMessage ?? context.l10n.reportReopenFailed,
        );
    }
  }

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final vm = context.watch<ReopenReportViewModel>();

    return NsSplashHost(
      visible: vm.saving,
      title: strings.processSendingReport,
      child: Scaffold(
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
                          strings.reportReopenTitle,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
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
                              strings.reportReopenHelp,
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Text(
                              strings.reportReopenPhotoLabel,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: tokens.heading,
                              ),
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(18),
                              child: SizedBox(
                                height: 180,
                                width: double.infinity,
                                child: vm.photo != null
                                    ? Image.memory(
                                        vm.photo!,
                                        key: const Key('reopen-report-photo'),
                                        fit: BoxFit.cover,
                                      )
                                    : Container(
                                        color: tokens.surfaceSoft,
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.add_a_photo_rounded,
                                          size: 40,
                                          color: tokens.muted,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            NsOutlineButton(
                              key: const Key('reopen-report-pick-photo'),
                              label: strings.reportReopenAddPhoto,
                              icon: Icons.photo_camera_rounded,
                              height: 44,
                              onPressed: () => _pickPhoto(context, vm),
                            ),
                            if (vm.showErrors && !vm.hasPhoto) ...[
                              const SizedBox(height: 6),
                              Text(
                                strings.reportReopenPhotoRequired,
                                key: const Key('reopen-report-photo-error'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            Text(
                              strings.reportReopenExplanationLabel,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: tokens.heading,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              key: const Key('reopen-report-explanation'),
                              controller: vm.explanation,
                              maxLength:
                                  ReportService.maxReopenExplanationLength,
                              maxLines: 5,
                              minLines: 3,
                              textCapitalization: TextCapitalization.sentences,
                              style: TextStyle(
                                fontSize: 14.5,
                                height: 1.45,
                                fontWeight: FontWeight.w600,
                                color: tokens.ink,
                              ),
                              decoration: InputDecoration(
                                hintText: strings.reportReopenExplanationHint,
                                counterStyle: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.muted,
                                ),
                                errorText: vm.showErrors && !vm.explanationValid
                                    ? strings.reportReopenExplanationShort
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
                        key: const Key('reopen-report-submit'),
                        label: strings.reportReopenConfirm,
                        icon: Icons.restart_alt_rounded,
                        isLoading: vm.saving,
                        onPressed: vm.canSubmit
                            ? () {
                                HapticFeedback.selectionClick();
                                _submit(context, vm);
                              }
                            : null,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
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
