import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../features/reports/view_models/report_issue_view_model.dart';
import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../models/report_media.dart';
import '../services/category_service.dart';
import '../services/location_service.dart';
import '../services/report_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_report_location_picker.dart';

/// Guided report wizard: category, photos & details, location, review & send.
///
/// A report carries up to five photos and one short clip. Photos are downscaled
/// before they are stored. Nothing is drafted: leaving the screen discards the
/// form, and a report that cannot be sent is queued on the phone instead of
/// being lost.
///
/// The visual language is the app's civic green, kept calm: one accent per
/// screen, airy spacing, hairline cards, and a slim progress bar in place of the
/// old numbered rail.
class ReportIssueScreen extends StatelessWidget {
  const ReportIssueScreen({
    super.key,
    this.reportService,
    this.imagePicker,
    this.initialCategory,
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
    this.locationService = const LocationService(),
  });

  /// Overridable for tests.
  final ReportService? reportService;

  /// Overridable for tests so the picker plugin is not needed.
  final ImagePicker? imagePicker;

  /// Category picked on the home feed, which skips straight to the details.
  final IssueCategory? initialCategory;

  /// Ward and municipality the report is routed to.
  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;

  /// Reads the address and ward for a spot picked on the map. Overridable for
  /// tests so the geocoder plugin is not needed.
  final LocationService locationService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ReportIssueViewModel>(
      create: (_) => ReportIssueViewModel(
        reportService: reportService,
        imagePicker: imagePicker,
        initialCategory: initialCategory,
        ward: ward,
        municipality: municipality,
        latitude: latitude,
        longitude: longitude,
        locationService: locationService,
      )..start(),
      child: const _ReportIssueView(),
    );
  }
}

/// One row of the attachment sheet.
enum _MediaAction { cameraPhoto, galleryPhotos, cameraVideo, galleryVideo }

/// A soft, desk-specific accent so each category reads at a glance. Kept muted
/// enough to sit quietly beside the forest-green brand colour.
Color _deskTint(BuildContext context, String desk) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final (light, dark) = switch (desk) {
    'roads' => (const Color(0xFFB4701E), const Color(0xFFE7B273)),
    'sanitation' => (const Color(0xFF3F8A28), const Color(0xFFA9D884)),
    'electricity' => (const Color(0xFFA68200), const Color(0xFFEBD873)),
    'water' => (const Color(0xFF2A72B5), const Color(0xFF8FC6EE)),
    'drainage' => (const Color(0xFF1B8181), const Color(0xFF7FD3D3)),
    'parks' => (const Color(0xFF357F3A), const Color(0xFF9BD59E)),
    _ => (const Color(0xFF5E6B74), const Color(0xFFB0BEC5)),
  };
  return isDark ? dark : light;
}

class _ReportIssueView extends StatelessWidget {
  const _ReportIssueView();

  Future<void> _addMedia(
    BuildContext context,
    ReportIssueViewModel vm,
    AppStrings strings,
  ) async {
    final canAddPhoto = vm.canAddPhoto;
    final canAddVideo = vm.canAddVideo;
    if (!canAddPhoto && !canAddVideo) {
      _showMessage(context, strings.reportPhotoLimit);
      return;
    }

    final action = await showModalBottomSheet<_MediaAction>(
      context: context,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        final tokens = NsColors.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.reportAddMedia,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  strings.reportMediaCounter(
                    vm.photoCount,
                    ReportMediaPolicy.maxPhotos,
                    ReportMediaPolicy.videoCount(vm.media),
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
                const SizedBox(height: 16),
                if (canAddPhoto) ...[
                  _SourceTile(
                    icon: Icons.photo_camera_rounded,
                    label: strings.reportPhotoCamera,
                    onTap: () =>
                        Navigator.of(sheetContext)
                            .pop(_MediaAction.cameraPhoto),
                  ),
                  const SizedBox(height: 10),
                  _SourceTile(
                    icon: Icons.photo_library_rounded,
                    label: strings.reportChoosePhotos,
                    onTap: () =>
                        Navigator.of(sheetContext)
                            .pop(_MediaAction.galleryPhotos),
                  ),
                  const SizedBox(height: 10),
                ],
                if (canAddVideo) ...[
                  _SourceTile(
                    icon: Icons.videocam_rounded,
                    label: strings.reportRecordVideo,
                    onTap: () =>
                        Navigator.of(sheetContext)
                            .pop(_MediaAction.cameraVideo),
                  ),
                  const SizedBox(height: 10),
                  _SourceTile(
                    icon: Icons.video_library_rounded,
                    label: strings.reportChooseVideo,
                    onTap: () =>
                        Navigator.of(sheetContext)
                            .pop(_MediaAction.galleryVideo),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !context.mounted) return;

    final isVideo =
        action == _MediaAction.cameraVideo ||
        action == _MediaAction.galleryVideo;
    final status = await switch (action) {
      _MediaAction.cameraPhoto => vm.pickPhotos(ImageSource.camera),
      _MediaAction.galleryPhotos => vm.pickPhotos(ImageSource.gallery),
      _MediaAction.cameraVideo => vm.pickVideo(ImageSource.camera),
      _MediaAction.galleryVideo => vm.pickVideo(ImageSource.gallery),
    };
    if (!context.mounted) return;

    switch (status) {
      case MediaPickStatus.added:
        break;
      case MediaPickStatus.photoLimit:
        _showMessage(context, strings.reportPhotoLimit);
      case MediaPickStatus.photoTooLarge:
        _showMessage(context, strings.reportPhotoTooLarge);
      case MediaPickStatus.videoTooLarge:
        _showMessage(context, strings.reportVideoTooLarge);
      case MediaPickStatus.failed:
        _showMessage(
          context,
          isVideo ? strings.reportMediaFailed : strings.reportPhotoFailed,
        );
    }
  }

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _goBack(BuildContext context, ReportIssueViewModel vm) async {
    if (vm.goBackStep()) return;
    await _cancelWizard(context, vm);
  }

  /// Leaves the wizard and clears everything that was entered, asking first
  /// when the form already holds something.
  Future<void> _cancelWizard(
    BuildContext context,
    ReportIssueViewModel vm,
  ) async {
    if (vm.hasContent) {
      final strings = context.l10n;
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(strings.reportCancelTitle),
          content: Text(strings.reportCancelMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.reportKeepEditing),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.reportDiscard),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }

    await vm.cancel();
    if (!context.mounted) return;
    Navigator.of(context).pop(false);
  }

  void _continue(ReportIssueViewModel vm) {
    if (!vm.canContinue) {
      vm.continueStep();
      return;
    }
    HapticFeedback.selectionClick();
    vm.continueStep();
  }

  Future<void> _submit(BuildContext context, ReportIssueViewModel vm) async {
    final filed = await vm.submit();
    if (!context.mounted || filed) return;
    _showMessage(
      context,
      vm.accountRemoved
          ? context.l10n.reportAccountRemoved
          : context.l10n.reportSubmitFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<ReportIssueViewModel>();
    // The location step owns the whole space left between the header and the
    // buttons, so its map can use it instead of scrolling.
    final mapStep = vm.step == 2 && vm.outcome == null && vm.loaded;

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(context, strings, vm),
              if (vm.outcome == null && vm.loaded)
                _WizardProgress(
                  step: vm.step,
                  stepLabel: switch (vm.step) {
                    0 => strings.reportStepCategory,
                    1 => strings.reportStepDetails,
                    2 => strings.reportStepLocation,
                    _ => strings.reportStepReview,
                  },
                  caption: strings.reportStepOf(vm.step + 1),
                ),
              Expanded(
                child: mapStep
                    ? _buildMapStep(context, strings, vm)
                    : SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: _buildBody(context, strings, vm),
                          ),
                        ),
                      ),
              ),
              if (vm.outcome == null && vm.loaded)
                _buildActions(context, strings, vm),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final done = vm.outcome != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 12, 0),
      child: Row(
        children: [
          NsBackButton(
            onPressed: done
                ? () => Navigator.of(context).pop(true)
                : () => _goBack(context, vm),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              done ? strings.reportSubmittedTitle : strings.reportWizardTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: tokens.heading,
                letterSpacing: -0.4,
              ),
            ),
          ),
          if (!done)
            IconButton(
              key: const Key('report-cancel'),
              tooltip: strings.cancel,
              visualDensity: VisualDensity.compact,
              onPressed: () => _cancelWizard(context, vm),
              icon: Icon(Icons.close_rounded, size: 20, color: tokens.muted),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    if (!vm.loaded) {
      return const SizedBox(
        height: 240,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final outcome = vm.outcome;
    if (outcome != null) {
      return _SuccessPanel(
        outcome: outcome,
        ward: vm.requestedWard,
        onDone: () => Navigator.of(context).pop(true),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey(vm.step),
        child: switch (vm.step) {
          0 => _buildCategoryStep(context, strings, vm),
          1 => _buildDetailsStep(context, strings, vm),
          2 => _buildLocationStep(context, strings, vm),
          _ => _buildReviewStep(context, strings, vm),
        },
      ),
    );
  }

  /// The location step takes the space the ward and municipality boxes used to
  /// fill: the map fills the step and one floating card names the spot. The
  /// ward is read from the pin, never typed.
  Widget _buildMapStep(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: _buildLocationStep(context, strings, vm),
        ),
      ),
    );
  }

  Widget _buildCategoryStep(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepTitle(text: strings.reportSelectCategoryTitle),
        const SizedBox(height: 6),
        _HelpText(strings.reportSelectCategoryHelp),
        const SizedBox(height: 20),
        ValueListenableBuilder<List<IssueCategory>>(
          valueListenable: CategoryService.instance.catalog,
          builder: (context, catalog, _) {
            final categories = [
              for (final category in catalog)
                if (category.active) category,
            ];
            if (categories.isEmpty) {
              return Text(
                strings.categoryNoItems,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              );
            }
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: categories.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 2.25,
              ),
              itemBuilder: (context, index) {
                final category = categories[index];
                return _CategoryCard(
                  key: Key('report-category-${category.key}'),
                  category: category,
                  label: category.label(strings),
                  selected: vm.category?.key == category.key,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    vm.selectCategory(category);
                  },
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildDetailsStep(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final photoMissing = !vm.hasPhoto;
    final descriptionMissing = !vm.descriptionValid;
    // The CTA stays disabled until the field is valid, so surface the reason as
    // soon as the citizen starts typing instead of waiting for a tap that the
    // disabled button would swallow.
    final showDescriptionError =
        descriptionMissing &&
        (vm.showErrors || vm.description.text.trim().isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepTitle(text: strings.reportMediaLabel),
        const SizedBox(height: 4),
        _HelpText(strings.reportMediaHint),
        const SizedBox(height: 14),
        // Smart Capture lives here, on the step where the photo is added: the
        // wizard skips the category step whenever a category was already picked
        // on the home feed, so a card there would never be seen.
        _SmartCaptureCard(strings: strings, vm: vm),
        const SizedBox(height: 16),
        _MediaEditor(
          media: vm.media,
          onAdd: () => _addMedia(context, vm, strings),
          onRemove: vm.removeMediaAt,
          addLabel: strings.reportAddMedia,
          videoBadge: strings.reportVideoBadge,
          counterLabel: strings.reportMediaCounter(
            vm.photoCount,
            ReportMediaPolicy.maxPhotos,
            ReportMediaPolicy.videoCount(vm.media),
          ),
          errorLabel: photoMissing && vm.showErrors
              ? strings.reportMediaMissing
              : null,
        ),
        const SizedBox(height: 28),
        _StepTitle(text: strings.reportDetailsLabel),
        const SizedBox(height: 10),
        TextField(
          key: const Key('report-description'),
          controller: vm.description,
          maxLength: ReportDraft.maxDescriptionLength,
          maxLines: 6,
          minLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: tokens.ink,
          ),
          decoration: InputDecoration(
            hintText: strings.reportDetailsHint,
            hintStyle: TextStyle(
              fontSize: 14,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.muted.withValues(alpha: 0.85),
            ),
            filled: true,
            fillColor: tokens.surface,
            contentPadding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: tokens.hairline, width: 1.2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 1.6,
              ),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.error,
                width: 1.2,
              ),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.error,
                width: 1.6,
              ),
            ),
            counterStyle: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
            errorStyle: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.error,
            ),
            errorText: showDescriptionError
                ? strings.reportDetailsTooShort
                : null,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          strings.reportMandatoryHint,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildLocationStep(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        children: [
          Positioned.fill(
            child: NsReportLocationPicker(
              key: const Key('report-location-map'),
              height: null,
              latitude: vm.latitudeValue,
              longitude: vm.longitudeValue,
              locationService: vm.locationService,
              onChanged: vm.onSpotPicked,
              onPlaceSelected: vm.onLandmarkSelected,
            ),
          ),
          // A soft scrim so the floating card always reads over the map.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 140,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      tokens.background.withValues(alpha: 0),
                      tokens.background.withValues(alpha: 0.55),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 12,
            child: _LocationCard(
              strings: strings,
              address: vm.addressLabel?.trim() ?? '',
              ward: vm.wardNumber,
              municipality: vm.municipalityName?.trim() ?? '',
              coordinates: vm.coordinatesLabel,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewStep(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final category = vm.category;
    if (category == null) return const SizedBox.shrink();

    final ward = vm.wardNumber;
    final wardLabel = ward == null
        ? strings.reportReviewNoLocation
        : strings.wardLabel('$ward');
    final municipality = vm.municipalityName?.trim() ?? '';
    final address = vm.addressLabel?.trim() ?? '';
    // Without a readable address the pinned coordinates still tell the ward
    // team where to go.
    final locationLine = address.isNotEmpty
        ? address
        : (vm.coordinatesLabel ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepTitle(text: strings.reportReviewTitle),
        const SizedBox(height: 6),
        _HelpText(strings.reportReviewEditHint),
        const SizedBox(height: 20),
        _ReviewCard(
          icon: category.icon,
          title: strings.reportStepCategory,
          editKey: const Key('report-edit-category'),
          editLabel: strings.reportEdit,
          onEdit: () => vm.startEdit(0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                category.label(strings),
                key: const Key('report-review-category'),
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                  letterSpacing: -0.2,
                ),
              ),
              if (vm.suggestionApplied && vm.suggestion != null) ...[
                const SizedBox(height: 3),
                Text(
                  strings.reportSmartCaptureReviewTag(
                    vm.suggestion!.confidencePercent,
                  ),
                  key: const Key('report-review-ai'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: tokens.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        _ReviewCard(
          icon: Icons.photo_library_rounded,
          title: strings.reportMediaLabel,
          editKey: const Key('report-edit-media'),
          editLabel: strings.reportEdit,
          onEdit: () => vm.startEdit(1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ReviewMediaStrip(
                media: vm.media,
                videoBadge: strings.reportVideoBadge,
              ),
              const SizedBox(height: 8),
              Text(
                strings.reportMediaCounter(
                  vm.photoCount,
                  ReportMediaPolicy.maxPhotos,
                  ReportMediaPolicy.videoCount(vm.media),
                ),
                key: const Key('report-review-media'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _ReviewCard(
          icon: Icons.place_rounded,
          title: strings.reportReviewLocation,
          editKey: const Key('report-edit-location'),
          editLabel: strings.reportEdit,
          onEdit: () => vm.startEdit(2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                wardLabel,
                key: const Key('report-review-location'),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              if (municipality.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  municipality,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Text(
                locationLine.isEmpty
                    ? strings.reportReviewNoAddress
                    : locationLine,
                key: const Key('report-review-address'),
                style: TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: locationLine.isEmpty ? tokens.muted : tokens.ink,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _ReviewCard(
          icon: Icons.notes_rounded,
          title: strings.reportReviewDescription,
          editKey: const Key('report-edit-description'),
          editLabel: strings.reportEdit,
          onEdit: () => vm.startEdit(1),
          child: Text(
            vm.description.text.trim(),
            key: const Key('report-review-description'),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
        ),
        const SizedBox(height: 14),
        _PrivacyNote(
          key: const Key('report-review-privacy'),
          title: strings.reportReviewPrivacyTitle,
          note: strings.reportReviewPrivacyNote,
        ),
      ],
    );
  }

  Widget _buildActions(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final canAct = vm.canContinue && !vm.submitting;
    final onReview = vm.step == ReportIssueViewModel.reviewStep;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: tokens.hairline.withValues(alpha: 0.8),
                  width: 1,
                ),
              ),
            ),
            child: Row(
              children: [
                if (vm.step > 0) ...[
                  SizedBox(
                    width: 104,
                    child: NsOutlineButton(
                      label: strings.back,
                      height: 52,
                      onPressed: vm.submitting
                          ? null
                          : () => _goBack(context, vm),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: NsPrimaryButton(
                    key: onReview
                        ? const Key('report-submit')
                        : const Key('report-continue'),
                    label: onReview
                        ? strings.reportSend
                        : (vm.returnToReview
                              ? strings.reportBackToReview
                              : strings.reportNext),
                    icon: onReview
                        ? Icons.send_rounded
                        : Icons.arrow_forward_rounded,
                    isLoading: vm.submitting,
                    onPressed: canAct
                        ? (onReview
                              ? () => _submit(context, vm)
                              : () => _continue(vm))
                        : null,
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

/// Slim progress bar: the current step's name on the left, "Step 2 of 4" on
/// the right, one hairline track underneath.
class _WizardProgress extends StatelessWidget {
  const _WizardProgress({
    required this.step,
    required this.stepLabel,
    required this.caption,
  });

  final int step;
  final String stepLabel;
  final String caption;

  static const _steps = 4;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              Row(
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Text(
                      stepLabel,
                      key: ValueKey(stepLabel),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                        color: tokens.heading,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  height: 5,
                  color: tokens.surfaceSoft,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      widthFactor: (step + 1) / _steps,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [scheme.primary, tokens.accentText],
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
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

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w800,
        height: 1.2,
        letterSpacing: -0.5,
        color: tokens.heading,
      ),
    );
  }
}

class _HelpText extends StatelessWidget {
  const _HelpText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.5,
        fontWeight: FontWeight.w600,
        color: tokens.muted,
      ),
    );
  }
}

/// US-24 Smart Capture: one photo in, a suggested category and severity out.
///
/// The card never blocks the wizard. While the photo is being read the grid
/// below stays tappable, and when there is no usable answer the card says so and
/// leaves manual selection to the citizen.
class _SmartCaptureCard extends StatelessWidget {
  const _SmartCaptureCard({required this.strings, required this.vm});

  final AppStrings strings;
  final ReportIssueViewModel vm;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final suggestion = vm.suggestion;
    final applied = vm.suggestionApplied && suggestion != null;
    final label = vm.category?.label(strings) ?? '';

    return Container(
      key: const Key('report-smart-capture'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: applied
            ? Color.alphaBlend(
                scheme.primary.withValues(alpha: 0.12),
                tokens.surface,
              )
            : tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: applied ? scheme.primary : tokens.border,
          width: applied ? 1.8 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 17, color: scheme.primary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  strings.reportSmartCaptureTitle,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (vm.scanning)
            Row(
              key: const Key('report-ai-scanning'),
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.reportSmartCaptureScanning,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                ),
              ],
            )
          else if (applied)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.reportSmartCaptureSuggestion(
                    label,
                    suggestion.confidencePercent,
                  ),
                  key: const Key('report-ai-suggestion'),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  strings.reportSmartCaptureSeverity,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: tokens.muted,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final priority in ReportPriority.values)
                      ChoiceChip(
                        key: Key('report-ai-priority-${priority.key}'),
                        label: Text(priority.label),
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: tokens.ink,
                        ),
                        selected: vm.priority == priority,
                        onSelected: (_) => vm.setPriority(priority),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  strings.reportSmartCaptureOverride,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vm.scanUnclear
                      ? strings.reportSmartCaptureUnclear
                      : strings.reportSmartCaptureHelp,
                  key: vm.scanUnclear ? const Key('report-ai-unclear') : null,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: vm.scanUnclear ? tokens.heading : tokens.muted,
                  ),
                ),
                const SizedBox(height: 10),
                // A Wrap, not a Row: the gallery label is long and a narrow
                // phone would otherwise overflow the card.
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    // The citizen often takes the photo first and only then asks
                    // what it is, so a photo already in the report can be read
                    // without picking it a second time.
                    if (vm.hasPhoto)
                      _ScanAction(
                        key: const Key('report-scan-attached'),
                        icon: Icons.auto_awesome_rounded,
                        label: strings.reportSmartCaptureScanPhoto,
                        onTap: vm.scanAttachedPhoto,
                      ),
                    _ScanAction(
                      key: const Key('report-scan-camera'),
                      icon: Icons.photo_camera_rounded,
                      label: strings.reportPhotoCamera,
                      onTap: vm.canAddPhoto
                          ? () => vm.scanPhoto(ImageSource.camera)
                          : null,
                    ),
                    _ScanAction(
                      key: const Key('report-scan-gallery'),
                      icon: Icons.photo_library_rounded,
                      label: strings.reportPhotoGallery,
                      onTap: vm.canAddPhoto
                          ? () => vm.scanPhoto(ImageSource.gallery)
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  strings.reportSmartCapturePrivacy,
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// One "take a photo" / "choose from gallery" action inside the scan card.
class _ScanAction extends StatelessWidget {
  const _ScanAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 15),
      label: Text(
        label,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.primary,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        side: BorderSide(color: tokens.border),
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tint = _deskTint(context, category.desk);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(
                    tint.withValues(alpha: isDark ? 0.18 : 0.12),
                    tokens.surface,
                  )
                : tokens.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? tint.withValues(alpha: isDark ? 0.8 : 0.65)
                  : tokens.hairline,
              width: selected ? 1.6 : 1.2,
            ),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(category.icon, size: 19, color: tint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.25,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              AnimatedScale(
                duration: const Duration(milliseconds: 160),
                scale: selected ? 1 : 0,
                child: Icon(Icons.check_circle_rounded, size: 18, color: tint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The attachment area: the first file previews large, the rest sit in a
/// compact row with one add tile. With nothing picked the whole zone invites
/// the first photo.
class _MediaEditor extends StatelessWidget {
  const _MediaEditor({
    required this.media,
    required this.onAdd,
    required this.onRemove,
    required this.addLabel,
    required this.videoBadge,
    required this.counterLabel,
    required this.errorLabel,
  });

  final List<ReportMedia> media;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final String addLabel;
  final String videoBadge;
  final String counterLabel;
  final String? errorLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final canAdd =
        ReportMediaPolicy.canAddPhoto(media) ||
        ReportMediaPolicy.canAddVideo(media);

    if (media.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _EmptyMediaZone(label: addLabel, onTap: onAdd),
          const SizedBox(height: 8),
          _caption(context, tokens),
        ],
      );
    }

    final hero = media.first;
    final rest = [
      for (var index = 1; index < media.length; index++)
        (index: index, media: media[index]),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _HeroMedia(
          key: const Key('report-media-0'),
          media: hero,
          videoBadge: videoBadge,
          onRemove: () => onRemove(0),
        ),
        if (rest.isNotEmpty || canAdd) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final entry in rest)
                _MediaThumb(
                  key: ValueKey('report-media-${entry.index}'),
                  media: entry.media,
                  index: entry.index,
                  videoBadge: videoBadge,
                  onRemove: () => onRemove(entry.index),
                ),
              if (canAdd) _AddTile(label: addLabel, onTap: onAdd),
            ],
          ),
        ],
        const SizedBox(height: 10),
        _caption(context, tokens),
      ],
    );
  }

  Widget _caption(BuildContext context, NsColors tokens) {
    final error = errorLabel;
    return Text(
      error ?? counterLabel,
      key: const Key('report-media-counter'),
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: error == null ? FontWeight.w600 : FontWeight.w700,
        color: error == null
            ? tokens.muted
            : Theme.of(context).colorScheme.error,
      ),
    );
  }
}

class _EmptyMediaZone extends StatelessWidget {
  const _EmptyMediaZone({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('report-photo'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 30),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              scheme.primary.withValues(alpha: 0.05),
              tokens.surface,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: tokens.hairline, width: 1.2),
          ),
          child: Column(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    scheme.primary.withValues(alpha: 0.14),
                    tokens.surface,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.add_a_photo_outlined,
                  size: 24,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroMedia extends StatelessWidget {
  const _HeroMedia({
    super.key,
    required this.media,
    required this.videoBadge,
    required this.onRemove,
  });

  final ReportMedia media;
  final String videoBadge;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final bytes = media.bytes;

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: AspectRatio(
        aspectRatio: 16 / 9.6,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (media.isVideo || bytes == null)
              Container(
                key: const Key('report-video-0'),
                color: tokens.surfaceSoft,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.play_circle_fill_rounded,
                      size: 42,
                      color: tokens.heading,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      videoBadge,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              )
            else
              Image.memory(
                bytes,
                key: const Key('report-photo-preview'),
                fit: BoxFit.cover,
              ),
            Positioned(
              top: 8,
              right: 8,
              child: _RemoveButton(
                key: const Key('report-media-remove-0'),
                onTap: onRemove,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaThumb extends StatelessWidget {
  const _MediaThumb({
    super.key,
    required this.media,
    required this.index,
    required this.videoBadge,
    required this.onRemove,
  });

  final ReportMedia media;
  final int index;
  final String videoBadge;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final bytes = media.bytes;

    return SizedBox(
      width: 78,
      height: 78,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: media.isVideo || bytes == null
                  ? Container(
                      key: Key('report-video-$index'),
                      color: tokens.surfaceSoft,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.play_circle_fill_rounded,
                            size: 26,
                            color: tokens.heading,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            videoBadge,
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Image.memory(
                      bytes,
                      key: index == 0
                          ? const Key('report-photo-preview')
                          : null,
                      width: 78,
                      height: 78,
                      fit: BoxFit.cover,
                    ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: _RemoveButton(
              key: Key('report-media-remove-$index'),
              onTap: onRemove,
              compact: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoveButton extends StatelessWidget {
  const _RemoveButton({super.key, required this.onTap, this.compact = false});

  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(compact ? 3 : 5),
          child: Icon(
            Icons.close_rounded,
            size: compact ? 13 : 16,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  const _AddTile({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('report-photo'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 78,
          height: 78,
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.hairline, width: 1.2),
          ),
          child: Icon(Icons.add_rounded, size: 24, color: scheme.primary),
        ),
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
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
    final scheme = Theme.of(context).colorScheme;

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
            border: Border.all(color: tokens.hairline, width: 1.1),
          ),
          child: Row(
            children: [
              Icon(icon, size: 19, color: scheme.primary),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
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

/// Floating card over the map: the address, the ward it routes to and the
/// pinned coordinates.
class _LocationCard extends StatelessWidget {
  const _LocationCard({
    required this.strings,
    required this.address,
    required this.ward,
    required this.municipality,
    required this.coordinates,
  });

  final AppStrings strings;
  final String address;
  final int? ward;
  final String municipality;
  final String? coordinates;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairline, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                scheme.primary.withValues(alpha: 0.12),
                tokens.surface,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.place_rounded, size: 18, color: scheme.primary),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ward == null
                      ? strings.reportReviewNoLocation
                      : strings.wardLabel('$ward'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
                if (municipality.isNotEmpty)
                  Text(
                    municipality,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
                const SizedBox(height: 2),
                Text(
                  address.isNotEmpty
                      ? address
                      : strings.reportLocationPickerHelp,
                  key: const Key('report-location-address'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                    color: address.isNotEmpty ? tokens.ink : tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          if (coordinates != null) ...[
            const SizedBox(width: 8),
            Text(
              coordinates!,
              key: const Key('report-coordinates'),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A review section: a small tinted icon, the section name, an inline "Edit"
/// button that jumps back to the matching wizard step, and the value itself.
class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    required this.icon,
    required this.title,
    required this.editKey,
    required this.editLabel,
    required this.onEdit,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Key editKey;
  final String editLabel;
  final VoidCallback onEdit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairline, width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    scheme.primary.withValues(alpha: 0.08),
                    tokens.surfaceSoft,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 15, color: scheme.primary),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: tokens.muted,
                  ),
                ),
              ),
              _ReviewEditButton(key: editKey, label: editLabel, onTap: onEdit),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 2, right: 4),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _ReviewEditButton extends StatelessWidget {
  const _ReviewEditButton({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_rounded, size: 13, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal strip of every attachment, in the order it was added.
class _ReviewMediaStrip extends StatelessWidget {
  const _ReviewMediaStrip({required this.media, required this.videoBadge});

  final List<ReportMedia> media;
  final String videoBadge;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    if (media.isEmpty) {
      return Text(
        videoBadge,
        style: TextStyle(fontSize: 12, color: tokens.muted),
      );
    }

    return SizedBox(
      height: 66,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: media.length,
        separatorBuilder: (context, index) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final item = media[index];
          final bytes = item.bytes;
          return ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 66,
              height: 66,
              child: item.isVideo || bytes == null
                  ? Container(
                      key: Key('report-review-video-$index'),
                      color: tokens.surfaceSoft,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.play_circle_fill_rounded,
                            size: 24,
                            color: tokens.heading,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            videoBadge,
                            style: TextStyle(
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Image.memory(
                      bytes,
                      key: index == 0 ? const Key('report-review-photo') : null,
                      width: 66,
                      height: 66,
                      fit: BoxFit.cover,
                    ),
            ),
          );
        },
      ),
    );
  }
}

/// Plain-language disclosure of what happens to the report and its media.
class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({super.key, required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1.1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 17, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The code the citizen quotes to the ward office, with one-tap copy.
class _TrackingCard extends StatelessWidget {
  const _TrackingCard({
    required this.code,
    required this.label,
    required this.hint,
    required this.copyLabel,
    required this.onCopy,
  });

  final String code;
  final String label;
  final String hint;
  final String copyLabel;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      key: const Key('report-tracking-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          scheme.primary.withValues(alpha: 0.06),
          tokens.surface,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.28),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  code,
                  key: const Key('report-tracking-id'),
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: tokens.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  key: const Key('report-tracking-copy'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: onCopy,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.copy_rounded,
                          size: 14,
                          color: tokens.heading,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          copyLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.heading,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            hint,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Calm confirmation: a soft check that settles in, the tracking code, and the
/// privacy reminder. No confetti — the report is a civic act, not a win.
class _SuccessPanel extends StatefulWidget {
  const _SuccessPanel({
    required this.outcome,
    required this.ward,
    required this.onDone,
  });

  final ReportOutcome outcome;
  final int? ward;
  final VoidCallback onDone;

  @override
  State<_SuccessPanel> createState() => _SuccessPanelState();
}

class _SuccessPanelState extends State<_SuccessPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _scale = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutBack,
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.6, curve: Curves.easeOut),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      // Respect the phone's "remove animations" setting.
      _controller.value = 1;
      return;
    }
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _copyTrackingCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(content: Text(context.l10n.reportTrackingCopied)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final report = widget.outcome.report;
    final queued = widget.outcome.queued;
    final ward = widget.ward;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(
          child: ScaleTransition(
            scale: _scale,
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: queued
                    ? tokens.surfaceSoft
                    : Color.alphaBlend(
                        scheme.primary.withValues(alpha: 0.14),
                        tokens.surface,
                      ),
                shape: BoxShape.circle,
                border: Border.all(
                  color: queued
                      ? tokens.hairline
                      : scheme.primary.withValues(alpha: 0.35),
                  width: 1.4,
                ),
              ),
              child: FadeTransition(
                opacity: _fade,
                child: Icon(
                  queued ? Icons.cloud_off_rounded : Icons.check_rounded,
                  size: 38,
                  color: queued ? tokens.muted : scheme.primary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          queued ? strings.reportQueuedTitle : strings.reportSubmittedTitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: tokens.heading,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          queued
              ? strings.reportQueuedBody
              : ward == null
              ? strings.reportSubmittedNoWard
              : strings.reportSubmittedBody(strings.wardLabel('$ward')),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 20),
        _TrackingCard(
          code: report.trackingCode,
          label: strings.reportTrackingLabel,
          hint: strings.reportTrackingHint,
          copyLabel: strings.reportTrackingCopy,
          onCopy: () => _copyTrackingCode(report.trackingCode),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairline, width: 1.1),
          ),
          child: Row(
            children: [
              Icon(report.category.icon, size: 19, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  report.category.label(strings),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: tokens.ink,
                  ),
                ),
              ),
              if (ward != null)
                NsChip(
                  label: strings.wardLabel('$ward'),
                  tone: NsChipTone.muted,
                  compact: true,
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _PrivacyNote(
          key: const Key('report-success-privacy'),
          title: strings.reportReviewPrivacyTitle,
          note: strings.reportReviewPrivacyNote,
        ),
        const SizedBox(height: 22),
        NsPrimaryButton(
          key: const Key('report-done'),
          label: strings.reportDone,
          icon: Icons.check_rounded,
          onPressed: widget.onDone,
        ),
      ],
    );
  }
}
