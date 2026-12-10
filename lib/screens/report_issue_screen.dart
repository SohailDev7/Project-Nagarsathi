import 'dart:async';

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
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_mascot.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_process_splash.dart';
import '../widgets/ns_report_location_picker.dart';

/// Guided report wizard, told as a conversation with Sathi.
///
/// Each step is one chapter: Sathi asks, the citizen answers with a rich card
/// (a category list, a camera deck, a map, or a ticket-style review), and a
/// single floating pill carries the flow forward. Progress is a named segmented
/// rail instead of a generic bar, and the screen keeps every key and validation
/// rule the wizard had before.
///
/// A report carries up to five photos and one short clip. Photos are downscaled
/// before they are stored. Nothing is drafted: leaving the screen discards the
/// form, and a report that cannot be sent is queued on the phone instead of
/// being lost.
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

/// The desk a category routes to, in words a citizen understands.
String _deskLine(String desk) => switch (desk) {
  'roads' => 'Roads & pavements',
  'sanitation' => 'Waste & cleanliness',
  'electricity' => 'Street lighting',
  'water' => 'Water supply',
  'drainage' => 'Drainage & sewers',
  'parks' => 'Parks & greenery',
  _ => 'Ward office',
};

class _ReportIssueView extends StatefulWidget {
  const _ReportIssueView();

  @override
  State<_ReportIssueView> createState() => _ReportIssueViewState();
}

class _ReportIssueViewState extends State<_ReportIssueView> {
  /// True from the tap on Send until the view model is done filing.
  bool _sending = false;

  /// Direction of the chapter transition, so Back slides the other way.
  int _lastStep = 0;
  bool _forward = true;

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
    if (_sending || vm.submitting) return;
    final strings = context.l10n;
    HapticFeedback.mediumImpact();
    setState(() => _sending = true);
    final filed = await vm.submit();
    if (!context.mounted || !mounted) return;
    setState(() => _sending = false);
    if (filed) return;
    _showMessage(
      context,
      vm.accountRemoved
          ? strings.reportAccountRemoved
          : strings.reportSubmitFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<ReportIssueViewModel>();
    final done = vm.outcome != null;

    if (vm.step != _lastStep) {
      _forward = vm.step > _lastStep;
      _lastStep = vm.step;
    }

    return Scaffold(
      body: Stack(
        children: [
          NsBackground(
            ambientGlow: true,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _buildTopBar(context, strings, vm),
                  if (!done && vm.loaded)
                    _StepRail(step: vm.step, strings: strings),
                  Expanded(child: _buildStage(context, strings, vm)),
                  if (!done && vm.loaded) _buildCta(context, strings, vm),
                ],
              ),
            ),
          ),
          Positioned.fill(
            child: NsProcessSplash(
              visible: _sending || vm.submitting,
              title: strings.processSendingReport,
              statuses: [
                strings.processUploadingMedia,
                strings.processFindingWard,
                strings.processFinishing,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final done = vm.outcome != null;
    final canGoBack = !done && vm.step > 0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
      child: Row(
        children: [
          if (canGoBack)
            TextButton.icon(
              key: const Key('report-back'),
              onPressed: vm.submitting ? null : () => _goBack(context, vm),
              icon: Icon(
                Icons.arrow_back_rounded,
                size: 16,
                color: tokens.muted,
              ),
              label: Text(
                strings.back,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: tokens.muted,
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Row(
                children: [
                  const NsLogo(size: 22, depth: 0),
                  const SizedBox(width: 8),
                  Text(
                    'NagarSathi',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.2,
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          const Spacer(),
          if (!done)
            IconButton(
              key: const Key('report-cancel'),
              tooltip: strings.cancel,
              visualDensity: VisualDensity.compact,
              onPressed: vm.submitting
                  ? null
                  : () => _cancelWizard(context, vm),
              icon: Icon(Icons.close_rounded, size: 20, color: tokens.muted),
            )
          else
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => Navigator.of(context).pop(true),
              icon: Icon(
                Icons.arrow_back_rounded,
                size: 20,
                color: tokens.muted,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStage(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    if (!vm.loaded) {
      return const Center(child: NsLogo(size: 44, depth: 0));
    }

    if (vm.outcome != null) {
      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: _SuccessPanel(
              outcome: vm.outcome!,
              ward: vm.requestedWard,
              onDone: () => Navigator.of(context).pop(true),
            ),
          ),
        ),
      );
    }

    if (vm.step == 2) {
      return _buildLocationStage(context, strings, vm);
    }

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              final begin = Offset(_forward ? 0.16 : -0.16, 0);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: begin,
                    end: Offset.zero,
                  ).animate(animation),
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.985,
                      end: 1,
                    ).animate(animation),
                    child: child,
                  ),
                ),
              );
            },
            child: KeyedSubtree(
              key: ValueKey(vm.step),
              child: switch (vm.step) {
                0 => _buildCategoryChapter(context, strings, vm),
                1 => _buildDetailsChapter(context, strings, vm),
                _ => _buildReviewChapter(context, strings, vm),
              },
            ),
          ),
        ),
      ),
    );
  }

  // ── Step 1: category ─────────────────────────────────────────────────────

  Widget _buildCategoryChapter(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Chapter(step: vm.step, title: strings.reportSelectCategoryTitle),
        const SizedBox(height: 14),
        _SathiAsk(strings.reportSelectCategoryHelp),
        const SizedBox(height: 18),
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
            return Column(
              children: [
                for (final category in categories)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CategoryRow(
                      key: Key('report-category-${category.key}'),
                      category: category,
                      label: category.label(strings),
                      deskLine: _deskLine(category.desk),
                      selected: vm.category?.key == category.key,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        vm.selectCategory(category);
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  // ── Step 2: camera + write-up ────────────────────────────────────────────

  Widget _buildDetailsChapter(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final tokens = NsColors.of(context);
    final photoMissing = !vm.hasPhoto;
    final descriptionMissing = !vm.descriptionValid;
    final showDescriptionError =
        descriptionMissing &&
        (vm.showErrors || vm.description.text.trim().isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Chapter(step: vm.step, title: strings.reportDetailsLabel),
        const SizedBox(height: 14),
        _SathiAsk(strings.reportMediaHint),
        const SizedBox(height: 18),
        // Smart Capture lives here, on the step where the photo is added: the
        // wizard skips the category step whenever a category was already picked
        // on the home feed, so a card there would never be seen.
        _SmartCaptureCard(strings: strings, vm: vm),
        const SizedBox(height: 16),
        _MediaDeck(
          media: vm.media,
          onAdd: () => _addMedia(context, vm, strings),
          onRemove: vm.removeMediaAt,
          addLabel: strings.reportAddPhoto,
          hint: strings.reportPhotoHint,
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
        const SizedBox(height: 14),
        _VoiceNoteCard(vm: vm, strings: strings),
        const SizedBox(height: 26),
        Text(
          strings.reportReviewDescription.toUpperCase(),
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 8),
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
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide(color: tokens.hairline, width: 1.2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.primary,
                width: 1.6,
              ),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
              borderSide: BorderSide(
                color: Theme.of(context).colorScheme.error,
                width: 1.2,
              ),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(20),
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
        const SizedBox(height: 20),
        _QuickTagsSection(vm: vm, strings: strings),
      ],
    );
  }

  // ── Step 3: map ──────────────────────────────────────────────────────────

  Widget _buildLocationStage(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Chapter(step: vm.step, title: strings.reportStepLocation),
              const SizedBox(height: 10),
              _SathiAsk(strings.reportLocationPickerHelp, compact: true),
              const SizedBox(height: 14),
              Expanded(
                child: ClipRRect(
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
                      Positioned(
                        left: 10,
                        right: 10,
                        bottom: 10,
                        child: _LocationSheet(
                          strings: strings,
                          address: vm.addressLabel?.trim() ?? '',
                          ward: vm.wardNumber,
                          municipality: vm.municipalityName?.trim() ?? '',
                          coordinates: vm.coordinatesLabel,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
    );
  }

  // ── Step 4: review ───────────────────────────────────────────────────────

  Widget _buildReviewChapter(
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
    final locationLine = address.isNotEmpty
        ? address
        : (vm.coordinatesLabel ?? '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Chapter(step: vm.step, title: strings.reportReviewTitle),
        const SizedBox(height: 14),
        _SathiAsk(strings.reportReviewEditHint),
        const SizedBox(height: 18),
        _Ticket(
          children: [
            _TicketRow(
              chipColor: _deskTint(context, category.desk),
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
                      fontWeight: FontWeight.w800,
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
            _TicketRow(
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
            _TicketRow(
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
            if (vm.voiceNote != null)
              _TicketRow(
                icon: Icons.graphic_eq_rounded,
                title: strings.reportVoiceNoteTitle,
                editKey: const Key('report-edit-voice-note'),
                editLabel: strings.reportEdit,
                onEdit: () => vm.startEdit(1),
                child: Text(
                  strings.reportVoiceNoteDuration(
                    vm.voiceNote?.durationSeconds ?? 0,
                  ),
                  key: const Key('report-review-voice-note'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
            _TicketRow(
              icon: Icons.notes_rounded,
              title: strings.reportReviewDescription,
              editKey: const Key('report-edit-description'),
              editLabel: strings.reportEdit,
              onEdit: () => vm.startEdit(1),
              isLast: vm.voiceNote == null && vm.quickTags.isEmpty,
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
            if (vm.quickTags.isNotEmpty)
              _TicketRow(
                icon: Icons.label_outline_rounded,
                title: strings.reportQuickTagsTitle,
                editKey: const Key('report-edit-quick-tags'),
                editLabel: strings.reportEdit,
                onEdit: () => vm.startEdit(1),
                isLast: true,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in vm.quickTags)
                      NsChip(
                        label: tag,
                        tone:
                            (ReportQuickTag.fromValue(tag)?.flagsHighPriority ??
                                false)
                            ? NsChipTone.sun
                            : NsChipTone.muted,
                        compact: true,
                      ),
                    if (vm.priority == ReportPriority.high)
                      NsChip(
                        label: vm.priority.label,
                        tone: NsChipTone.sun,
                        compact: true,
                      ),
                  ],
                ),
              ),
          ],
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

  // ── Floating action ──────────────────────────────────────────────────────

  Widget _buildCta(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
  ) {
    final onReview = vm.step == ReportIssueViewModel.reviewStep;
    final canAct = vm.canContinue && !vm.submitting;

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: NsPrimaryButton(
            key: onReview
                ? const Key('report-submit')
                : const Key('report-continue'),
            label: onReview
                ? strings.reportSend
                : (vm.returnToReview
                      ? strings.reportBackToReview
                      : strings.reportNext),
            icon: onReview ? Icons.send_rounded : Icons.arrow_forward_rounded,
            height: 56,
            isLoading: false,
            onPressed: canAct
                ? (onReview ? () => _submit(context, vm) : () => _continue(vm))
                : null,
          ),
        ),
      ),
    );
  }
}

/// The named segmented rail at the top of the wizard.
class _StepRail extends StatelessWidget {
  const _StepRail({required this.step, required this.strings});

  final int step;
  final AppStrings strings;

  static const _count = 4;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final labels = [
      strings.reportStepCategory,
      strings.reportStepDetails,
      strings.reportStepLocation,
      strings.reportStepReview,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            children: [
              Row(
                children: [
                  for (var index = 0; index < _count; index++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: index == _count - 1 ? 0 : 6,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          height: 4,
                          decoration: BoxDecoration(
                            color: index <= step ? null : tokens.hairline,
                            gradient: index <= step
                                ? LinearGradient(
                                    colors: [
                                      scheme.primary,
                                      tokens.accentBright,
                                    ],
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                children: [
                  for (var index = 0; index < _count; index++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: index == _count - 1 ? 0 : 6,
                        ),
                        child: Text(
                          labels[index],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            height: 1.1,
                            fontWeight: index == step
                                ? FontWeight.w900
                                : FontWeight.w700,
                            letterSpacing: 0.1,
                            color: index <= step
                                ? tokens.heading
                                : tokens.muted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Editorial chapter heading: "STEP 2 OF 4" then the question itself.
class _Chapter extends StatelessWidget {
  const _Chapter({required this.step, required this.title});

  final int step;
  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.reportStepOf(step + 1).toUpperCase(),
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.7,
            color: tokens.accentText,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          title,
          style: TextStyle(
            fontSize: 27,
            height: 1.12,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.9,
            color: tokens.heading,
          ),
        ),
      ],
    );
  }
}

/// Sathi's line: a small yeti avatar beside a speech bubble.
class _SathiAsk extends StatelessWidget {
  const _SathiAsk(this.text, {this.compact = false});

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: tokens.mint,
            shape: BoxShape.circle,
            border: Border.all(color: tokens.hairline, width: 1.1),
          ),
          child: const NsMascot(size: 34, mood: NsMascotMood.happy),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Container(
            padding: EdgeInsets.fromLTRB(13, compact ? 9 : 10, 13, 10),
            decoration: BoxDecoration(
              color: tokens.surface,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(color: tokens.hairline, width: 1.1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SATHI',
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.3,
                    color: tokens.accentText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  text,
                  maxLines: compact ? 2 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.42,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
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

/// A full-width, tall category row with its desk and accent.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.category,
    required this.label,
    required this.deskLine,
    required this.selected,
    required this.onTap,
  });

  final IssueCategory category;
  final String label;
  final String deskLine;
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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(
                    tint.withValues(alpha: isDark ? 0.16 : 0.10),
                    tokens.surface,
                  )
                : tokens.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? tint.withValues(alpha: isDark ? 0.8 : 0.6)
                  : tokens.hairline,
              width: selected ? 1.6 : 1.1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(category.icon, size: 22, color: tint),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.2,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        color: tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      deskLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? tint : Colors.transparent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? tint : tokens.hairline,
                    width: 1.4,
                  ),
                ),
                child: Icon(
                  selected ? Icons.check_rounded : Icons.chevron_right_rounded,
                  size: 15,
                  color: selected
                      ? (isDark ? tokens.background : Colors.white)
                      : tokens.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The voice-note row on the details step.
///
/// One tap records up to a minute, the transcript lands in the description
/// field where it can be edited, and the audio travels with the report so a ward
/// officer can listen to it directly.
class _QuickTagsSection extends StatelessWidget {
  const _QuickTagsSection({required this.vm, required this.strings});

  final ReportIssueViewModel vm;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final selected = vm.quickTags;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                strings.reportQuickTagsTitle.toUpperCase(),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
                  color: tokens.muted,
                ),
              ),
            ),
            Text(
              '${selected.length}/${ReportDraft.maxQuickTags}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: selected.length >= ReportDraft.maxQuickTags
                    ? scheme.primary
                    : tokens.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          strings.reportQuickTagsHint,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tag in ReportQuickTag.values)
              FilterChip(
                key: Key('report-quick-tag-${tag.key}'),
                label: Text(
                  tag.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected.contains(tag.label)
                        ? (tag.flagsHighPriority
                              ? scheme.error
                              : scheme.primary)
                        : tokens.ink,
                  ),
                ),
                selected: selected.contains(tag.label),
                showCheckmark: false,
                selectedColor: (tag.flagsHighPriority
                        ? scheme.error
                        : scheme.primary)
                    .withValues(alpha: 0.14),
                backgroundColor: tokens.surface,
                side: BorderSide(
                  color: selected.contains(tag.label)
                      ? (tag.flagsHighPriority
                            ? scheme.error
                            : scheme.primary)
                      : tokens.hairline,
                  width: 1.2,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(999),
                ),
                onSelected: (_) {
                  final ok = vm.toggleQuickTag(tag.label);
                  if (!ok) {
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(strings.reportQuickTagsLimit)),
                      );
                  }
                },
              ),
          ],
        ),
        if (vm.priority == ReportPriority.high) ...[
          const SizedBox(height: 10),
          NsChip(
            key: const Key('report-quick-tags-high-priority'),
            icon: Icons.priority_high_rounded,
            label: strings.reportQuickTagsUrgentNotice,
            tone: NsChipTone.sun,
            compact: true,
          ),
        ],
      ],
    );
  }
}

class _VoiceNoteCard extends StatelessWidget {
  const _VoiceNoteCard({required this.vm, required this.strings});

  final ReportIssueViewModel vm;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final note = vm.voiceNote;
    final recording = vm.recording;
    final error = _errorLabel(vm.voiceError);

    final subtitle = recording
        ? strings.reportVoiceNoteTapStop
        : vm.transcribing
        ? strings.reportVoiceNoteTranscribing
        : note == null
        ? strings.reportVoiceNoteHint
        : strings.reportVoiceNoteReady;

    final title = recording
        ? 'REC ${strings.reportVoiceNoteDuration(vm.recordSeconds)}'
        : note == null
        ? strings.reportVoiceNoteTitle
        : '${strings.reportVoiceNoteTitle} · '
              '${strings.reportVoiceNoteDuration(note.durationSeconds ?? 0)}';

    return Container(
      key: const Key('report-voice-note'),
      padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              scheme.primary.withValues(alpha: isDark ? 0.16 : 0.09),
              tokens.surface,
            ),
            tokens.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: recording
              ? scheme.error.withValues(alpha: 0.55)
              : tokens.hairline,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _VoiceOrb(
                recording: recording,
                busy: vm.transcribing,
                tokens: tokens,
                color: recording ? scheme.error : scheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: recording ? 0.4 : -0.2,
                        color: recording ? scheme.error : tokens.heading,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (recording)
                _RoundAction(
                  key: const Key('report-voice-note-stop'),
                  icon: Icons.stop_rounded,
                  color: scheme.error,
                  foreground: Colors.white,
                  onTap: () => unawaited(vm.stopVoiceNote()),
                )
              else if (note == null)
                _RoundAction(
                  key: const Key('report-voice-note-record'),
                  icon: Icons.mic_rounded,
                  color: scheme.primary,
                  foreground: Colors.white,
                  onTap: () => unawaited(vm.startVoiceNote()),
                )
              else
                _RoundAction(
                  key: const Key('report-voice-note-delete'),
                  icon: Icons.delete_outline_rounded,
                  color: tokens.surfaceSoft,
                  foreground: tokens.muted,
                  onTap: () {
                    vm.removeVoiceNote();
                    ScaffoldMessenger.maybeOf(context)
                      ?..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(strings.reportVoiceNoteDeleted),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                  },
                ),
            ],
          ),
          if (!recording) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.translate_rounded,
                  size: 14,
                  color: tokens.muted,
                ),
                const SizedBox(width: 6),
                Text(
                  strings.reportVoiceNoteLanguage,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: tokens.muted,
                  ),
                ),
                const Spacer(),
                _LanguageChip(
                  key: const Key('report-voice-note-lang-ne'),
                  label: strings.reportVoiceNoteLanguageNepali,
                  selected: vm.voiceLanguage == 'ne',
                  enabled: !vm.transcribing && !vm.submitting,
                  tokens: tokens,
                  accent: scheme.primary,
                  onTap: () => vm.setVoiceLanguage('ne'),
                ),
                const SizedBox(width: 6),
                _LanguageChip(
                  key: const Key('report-voice-note-lang-en'),
                  label: strings.reportVoiceNoteLanguageEnglish,
                  selected: vm.voiceLanguage == 'en',
                  enabled: !vm.transcribing && !vm.submitting,
                  tokens: tokens,
                  accent: scheme.primary,
                  onTap: () => vm.setVoiceLanguage('en'),
                ),
              ],
            ),
          ],
          if (vm.transcribing) ...[
            const SizedBox(height: 11),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                minHeight: 3,
                backgroundColor: tokens.surfaceSoft,
                color: scheme.primary,
              ),
            ),
          ],
          if (!vm.transcribing && vm.hasTranscript) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('report-voice-note-transcript'),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: isDark ? 0.14 : 0.07),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.check_circle_rounded,
                    size: 15,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.reportVoiceNoteTranscriptReady,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          vm.voiceTranscript ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            color: tokens.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (error != null) ...[
            const SizedBox(height: 8),
            Text(
              error,
              key: const Key('report-voice-note-error'),
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          if (note != null && error != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('report-voice-note-retry'),
                onPressed: () => unawaited(vm.transcribeVoiceNote()),
                child: Text(strings.reportVoiceNoteRetry),
              ),
            ),
        ],
      ),
    );
  }

  String? _errorLabel(String? code) => switch (code) {
    null => null,
    'permission' => strings.reportVoiceNotePermission,
    'unavailable' => strings.reportVoiceNoteUnavailable,
    'empty' => strings.reportVoiceNoteEmptyTranscript,
    'recordFailed' => strings.reportVoiceNoteRecordFailed,
    _ => strings.reportVoiceNoteTranscriptFailed,
  };
}

/// A small pill that chooses the spoken language for the note.
class _LanguageChip extends StatelessWidget {
  const _LanguageChip({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.tokens,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final NsColors tokens;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.14)
                : tokens.surfaceSoft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? accent : tokens.hairline,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected
                  ? accent
                  : enabled
                  ? tokens.ink
                  : tokens.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// The mic (or stop) badge that pulses while a take is running.
class _VoiceOrb extends StatefulWidget {
  const _VoiceOrb({
    required this.recording,
    required this.busy,
    required this.tokens,
    required this.color,
  });

  final bool recording;
  final bool busy;
  final NsColors tokens;
  final Color color;

  @override
  State<_VoiceOrb> createState() => _VoiceOrbState();
}

class _VoiceOrbState extends State<_VoiceOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _VoiceOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recording != oldWidget.recording) _sync();
  }

  void _sync() {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.recording && !reduceMotion) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else if (_pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 42,
      height: 42,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, child) {
          final glow = widget.recording ? 0.14 + _pulse.value * 0.22 : 0.0;
          return DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Color.alphaBlend(
                widget.color.withValues(alpha: glow),
                widget.tokens.surface,
              ),
            ),
            child: child,
          );
        },
        child: Center(
          child: widget.busy
              ? SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: widget.color,
                  ),
                )
              : Icon(
                  widget.recording
                      ? Icons.graphic_eq_rounded
                      : Icons.mic_rounded,
                  size: 21,
                  color: widget.color,
                ),
        ),
      ),
    );
  }
}

/// A circular tap target used for record, stop and remove.
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    super.key,
    required this.icon,
    required this.color,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 20, color: foreground),
        ),
      ),
    );
  }
}

/// The attachment deck: one big capture card while empty, then a hero preview
/// with the rest of the files and one add tile beside them.
class _MediaDeck extends StatelessWidget {
  const _MediaDeck({
    required this.media,
    required this.onAdd,
    required this.onRemove,
    required this.addLabel,
    required this.hint,
    required this.videoBadge,
    required this.counterLabel,
    required this.errorLabel,
  });

  final List<ReportMedia> media;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final String addLabel;
  final String hint;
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
          _CaptureCard(label: addLabel, hint: hint, onTap: onAdd),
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

/// The empty camera-first card: the biggest target on the step.
class _CaptureCard extends StatelessWidget {
  const _CaptureCard({
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('report-photo'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color.alphaBlend(
                  scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12),
                  tokens.surface,
                ),
                tokens.surface,
              ],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: tokens.hairline, width: 1.2),
          ),
          child: Column(
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    scheme.primary.withValues(alpha: isDark ? 0.22 : 0.16),
                    tokens.surface,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.photo_camera_rounded,
                  size: 27,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hint,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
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

/// The pull-up card that holds the address over the map.
class _LocationSheet extends StatelessWidget {
  const _LocationSheet({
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
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 13),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.hairline, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: 0.4),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 4,
            decoration: BoxDecoration(
              color: tokens.hairline,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(height: 10),
          Row(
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
                child: Icon(
                  Icons.place_rounded,
                  size: 18,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            ward == null
                                ? strings.reportReviewNoLocation
                                : strings.wardLabel('$ward'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: tokens.heading,
                            ),
                          ),
                        ),
                        if (coordinates != null)
                          Text(
                            coordinates!,
                            key: const Key('report-coordinates'),
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                      ],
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
            ],
          ),
        ],
      ),
    );
  }
}

/// The review as a ticket: a vertical rail runs through every section.
class _Ticket extends StatelessWidget {
  const _Ticket({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

class _TicketRow extends StatelessWidget {
  const _TicketRow({
    required this.icon,
    required this.title,
    required this.editKey,
    required this.editLabel,
    required this.onEdit,
    required this.child,
    this.chipColor,
    this.isLast = false,
  });

  final IconData icon;
  final String title;
  final Key editKey;
  final String editLabel;
  final VoidCallback onEdit;
  final Widget child;

  /// Optional accent for the rail dot (the category's desk tint).
  final Color? chipColor;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final dotColor = chipColor ?? scheme.primary;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 26,
            child: Column(
              children: [
                const SizedBox(height: 16),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Center(
                      child: Container(width: 2, color: tokens.hairline),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
              child: Container(
                padding: const EdgeInsets.fromLTRB(13, 11, 8, 13),
                decoration: BoxDecoration(
                  color: tokens.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tokens.hairline, width: 1.1),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 15, color: scheme.primary),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            title.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.1,
                              color: tokens.muted,
                            ),
                          ),
                        ),
                        _ReviewEditButton(
                          key: editKey,
                          label: editLabel,
                          onTap: onEdit,
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: child,
                    ),
                  ],
                ),
              ),
            ),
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
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.edit_rounded, size: 12, color: scheme.primary),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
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
        const SizedBox(height: 18),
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
            fontSize: 24,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.6,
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
          height: 54,
          onPressed: widget.onDone,
        ),
      ],
    );
  }
}
