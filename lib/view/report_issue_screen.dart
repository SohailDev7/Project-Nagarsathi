import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../viewmodel/report_issue_view_model.dart';
import '../constants/app_strings.dart';
import '../model/civic_report.dart';
import '../model/issue_category.dart';
import '../model/report_media.dart';
import '../repo/category_service.dart';
import '../repo/location_service.dart';
import '../repo/report_service.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_duplicate_report_alert.dart';
import '../widgets/ns_logo.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_process_splash.dart';
import '../widgets/ns_report_location_picker.dart';
import '../widgets/report_wizard_palette.dart';

/// Guided report wizard with a clean, Apple-inspired hybrid civic design.
///
/// Four focused steps — Location, Details & Media, Category, and Review — sit
/// on an iOS-grouped canvas with hairline dividers, frosted glass chrome,
/// smooth spring transitions, and a flat pill CTA bar.
///
/// A report carries up to five photos, one short video clip, and an optional
/// voice note. Nothing is drafted: leaving the screen discards the form, and a
/// report that cannot be sent is queued locally instead of being lost.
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

/// One row of the iOS-style attachment sheet.
enum _MediaAction { cameraPhoto, galleryPhotos }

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
  static const _springCurve = Cubic(0.22, 1.0, 0.36, 1.0);

  bool _sending = false;
  int _lastStep = 0;
  bool _forward = true;

  Future<void> _addMedia(
    BuildContext context,
    ReportIssueViewModel vm,
    AppStrings strings,
  ) async {
    final canAddPhoto = vm.canAddPhoto;
    if (!canAddPhoto) {
      _showMessage(context, strings.reportPhotoLimit);
      return;
    }

    HapticFeedback.selectionClick();
    final action = await showModalBottomSheet<_MediaAction>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      isScrollControlled: true,
      builder: (sheetContext) {
        final p = ReportWizardPalette.of(context);
        final items = <({_MediaAction action, IconData icon, String label})>[
          if (canAddPhoto) ...[
            (
              action: _MediaAction.cameraPhoto,
              icon: Icons.photo_camera_outlined,
              label: strings.reportPhotoCamera,
            ),
            (
              action: _MediaAction.galleryPhotos,
              icon: Icons.photo_library_outlined,
              label: strings.reportChoosePhotos,
            ),
          ],
        ];

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WizardGroupedCard(
                  radius: 26,
                  color: p.surface,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                        child: Column(
                          children: [
                            Container(
                              width: 36,
                              height: 5,
                              decoration: BoxDecoration(
                                color: p.muted.withValues(alpha: 0.28),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              strings.reportAddMedia,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.35,
                                color: p.heading,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              strings.reportMediaCounter(
                                vm.photoCount,
                                ReportMediaPolicy.maxPhotos,
                                ReportMediaPolicy.videoCount(vm.media),
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: p.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      for (var i = 0; i < items.length; i++) ...[
                        Divider(
                          height: 0.75,
                          thickness: 0.75,
                          indent: 72,
                          color: p.hairline,
                        ),
                        _ActionSheetRow(
                          icon: items[i].icon,
                          label: items[i].label,
                          onTap: () =>
                              Navigator.of(sheetContext).pop(items[i].action),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                WizardGroupedCard(
                  radius: 22,
                  color: p.surface,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => Navigator.of(sheetContext).pop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 17),
                        child: Text(
                          strings.cancel,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.25,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (action == null || !context.mounted) return;

    final status = await switch (action) {
      _MediaAction.cameraPhoto => vm.pickPhotos(ImageSource.camera),
      _MediaAction.galleryPhotos => vm.pickPhotos(ImageSource.gallery),
    };
    if (!context.mounted) return;

    switch (status) {
      case MediaPickStatus.added:
        break;
      case MediaPickStatus.photoLimit:
        _showMessage(context, strings.reportPhotoLimit);
      case MediaPickStatus.photoTooLarge:
        _showMessage(context, strings.reportPhotoTooLarge);
      case MediaPickStatus.failed:
        _showMessage(context, strings.reportPhotoFailed);
    }
  }

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _goBack(BuildContext context, ReportIssueViewModel vm) async {
    HapticFeedback.selectionClick();
    if (vm.goBackStep()) return;
    await _cancelWizard(context, vm);
  }

  /// Leaves the wizard and clears everything entered, confirming first when
  /// the form already holds content.
  Future<void> _cancelWizard(
    BuildContext context,
    ReportIssueViewModel vm,
  ) async {
    if (vm.hasContent) {
      final strings = context.l10n;
      final p = ReportWizardPalette.of(context);
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: p.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: p.hairline, width: 0.75),
          ),
          title: Text(
            strings.reportCancelTitle,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: p.heading,
            ),
          ),
          content: Text(
            strings.reportCancelMessage,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              fontWeight: FontWeight.w500,
              color: p.muted,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                strings.reportKeepEditing,
                style: TextStyle(fontWeight: FontWeight.w600, color: p.accent),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                strings.reportDiscard,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: p.destructive,
                ),
              ),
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
    if (vm.showDuplicatePopup) {
      await _showDuplicatePopup(context, vm, strings);
      return;
    }
    if (filed) return;
    _showMessage(
      context,
      vm.accountRemoved
          ? strings.reportAccountRemoved
          : strings.reportSubmitFailed,
    );
  }

  Future<void> _showDuplicatePopup(
    BuildContext context,
    ReportIssueViewModel vm,
    AppStrings strings,
  ) async {
    if (vm.duplicateMatches.isEmpty) {
      vm.closeDuplicatePopup();
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.42),
      elevation: 0,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (sheetContext) => NsDuplicateReportAlert(
        matches: vm.duplicateMatches,
        strings: strings,
        onUpvote: (report) => vm.upvoteExisting(report),
        onSubmitAnyway: vm.dismissDuplicateAlert,
        onClose: vm.closeDuplicatePopup,
      ),
    );
    if (!context.mounted || !mounted) return;
    // A swipe-down or outside tap closes the sheet without a callback; reset
    // the popup state so the next Send tap checks for duplicates again.
    if (vm.showDuplicatePopup) vm.closeDuplicatePopup();
    if (action == 'upvoted') {
      _showMessage(context, strings.reportDuplicateUpvoted);
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final vm = context.watch<ReportIssueViewModel>();
    final p = ReportWizardPalette.of(context);
    final done = vm.outcome != null;

    if (vm.step != _lastStep) {
      _forward = vm.step > _lastStep;
      _lastStep = vm.step;
    }

    return Scaffold(
      backgroundColor: p.canvas,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                _buildTopBar(context, strings, vm, p),
                if (!done && vm.loaded) _ThinProgressBar(step: vm.step),
                Expanded(child: _buildStage(context, strings, vm, p)),
                if (!done && vm.loaded) _buildCta(context, strings, vm, p),
              ],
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
    ReportWizardPalette p,
  ) {
    final done = vm.outcome != null;
    final canGoBack = !done && vm.step > 0;
    final navStepTitle = switch (vm.step) {
      0 => strings.reportStepLocation,
      1 => strings.reportStepDetails,
      2 => strings.reportStepCategory,
      _ => strings.reportStepReview,
    };

    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: canGoBack
                    ? TextButton.icon(
                        key: const Key('report-back'),
                        onPressed: vm.submitting
                            ? null
                            : () => _goBack(context, vm),
                        icon: Icon(
                          Icons.arrow_back_ios_new_rounded,
                          size: 15,
                          color: p.accent,
                        ),
                        label: Text(
                          strings.back,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: p.accent,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          minimumSize: const Size(44, 44),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const NsLogo(size: 22, depth: 0),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                'NagarSathi',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.25,
                                  color: p.heading,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
            if (!done && vm.loaded)
              Flexible(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    navStepTitle,
                    key: ValueKey(navStepTitle),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.25,
                      color: p.heading,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: !done
                    ? _CircleChromeButton(
                        key: const Key('report-cancel'),
                        tooltip: strings.cancel,
                        icon: Icons.close_rounded,
                        onTap: vm.submitting
                            ? null
                            : () => _cancelWizard(context, vm),
                      )
                    : _CircleChromeButton(
                        icon: Icons.close_rounded,
                        onTap: () => Navigator.of(context).pop(true),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStage(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
    ReportWizardPalette p,
  ) {
    if (!vm.loaded) {
      return const Center(child: NsLogo(size: 40, depth: 0));
    }

    if (vm.outcome != null) {
      return SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 36),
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

    // Step 0 is the location picker.
    if (vm.step == 0) {
      return _buildLocationStage(context, strings, vm, p);
    }

    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 36),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 300),
            switchInCurve: _springCurve,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              if (reduceMotion) return child;
              final begin = Offset(_forward ? 0.08 : -0.08, 0);
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: begin,
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: KeyedSubtree(
              key: ValueKey(vm.step),
              child: switch (vm.step) {
                1 => _buildDetailsChapter(context, strings, vm, p),
                2 => _buildCategoryChapter(context, strings, vm, p),
                _ => _buildReviewChapter(context, strings, vm, p),
              },
            ),
          ),
        ),
      ),
    );
  }

  // ── Step 2: category (the last step before the review) ────────────────────

  Widget _buildCategoryChapter(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
    ReportWizardPalette p,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepHeader(
          step: vm.step,
          title: strings.reportSelectCategoryTitle,
          subtitle: vm.isEmergency
              ? strings.reportEmergencyCategorySubtitle
              : strings.reportSelectCategoryHelp,
        ),
        const SizedBox(height: 18),
        _EmergencyHazardCard(vm: vm, strings: strings),
        const SizedBox(height: 16),
        ValueListenableBuilder<List<IssueCategory>>(
          valueListenable: CategoryService.instance.catalog,
          builder: (context, catalog, _) {
            final categories = vm.isEmergency
                ? vm.emergencyCategories
                : CategoryService.instance.active;
            if (categories.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  strings.categoryNoItems,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: p.muted,
                  ),
                ),
              );
            }
            // One flat list: no parent groups.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WizardGroupedCard(
                  radius: 22,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < categories.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 0.75,
                            thickness: 0.75,
                            indent: 72,
                            endIndent: 16,
                            color: p.hairline,
                          ),
                        _CategoryRow(
                          key: Key('report-category-${categories[i].key}'),
                          category: categories[i],
                          label: categories[i].label(strings),
                          deskLine: _deskLine(categories[i].desk),
                          selected: vm.category?.key == categories[i].key,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            vm.selectCategory(categories[i]);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                if (vm.category != null) ...[
                  const SizedBox(height: 16),
                  WizardGroupedCard(
                    radius: 22,
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: _QuickTagsSection(vm: vm, strings: strings),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  // ── Step 1: camera + voice + write-up ────────────────────────────────────

  Widget _buildDetailsChapter(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
    ReportWizardPalette p,
  ) {
    final photoMissing = !vm.hasPhoto;
    final descriptionMissing = !vm.descriptionValid;
    final showDescriptionError =
        descriptionMissing &&
        (vm.showErrors || vm.description.text.trim().isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepHeader(
          step: vm.step,
          title: strings.reportDetailsLabel,
          subtitle: strings.reportMediaHint,
          compact: true,
        ),
        const SizedBox(height: 12),
        _EmergencyHazardCard(vm: vm, strings: strings, compact: true),
        const SizedBox(height: 10),
        // Photos, video and Yeti AI share one grouped card so the form stays
        // tight and the voice note + description stay above the fold.
        WizardGroupedCard(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _MediaDeck(
                media: vm.media,
                onAdd: () => _addMedia(context, vm, strings),
                onRemove: vm.removeMediaAt,
                sectionLabel: strings.reportMediaLabel,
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
              // Shown only when the citizen turned Yeti AI on in Settings.
              if (vm.smartCaptureEnabled) ...[
                const SizedBox(height: 8),
                Divider(height: 0.75, thickness: 0.75, color: p.hairline),
                const SizedBox(height: 8),
                _YetiAnalysisCard(strings: strings, vm: vm),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        _VoiceNotePill(vm: vm, strings: strings),
        const SizedBox(height: 14),
        Text(
          strings.reportReviewDescription,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          key: const Key('report-description'),
          controller: vm.description,
          inputFormatters: [
            LengthLimitingTextInputFormatter(ReportDraft.maxDescriptionLength),
          ],
          maxLines: 6,
          minLines: 3,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(
            fontSize: 15.5,
            height: 1.48,
            fontWeight: FontWeight.w500,
            color: p.ink,
          ),
          decoration: InputDecoration(
            hintText: strings.reportDetailsHint,
            hintStyle: TextStyle(
              fontSize: 15,
              height: 1.45,
              fontWeight: FontWeight.w400,
              color: p.muted.withValues(alpha: 0.78),
            ),
            filled: true,
            fillColor: p.surface,
            contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: p.hairline, width: 0.75),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: p.accent, width: 1.6),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: p.destructive, width: 1.0),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: BorderSide(color: p.destructive, width: 1.6),
            ),
            errorStyle: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.destructive,
            ),
            errorText: showDescriptionError
                ? strings.reportDetailsTooShort
                : null,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          strings.reportMandatoryHint,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: p.muted,
          ),
        ),
      ],
    );
  }
  // ── Step 0: edge-to-edge map (new workflow; was step 2/3) ─────────────────

  Widget _buildLocationStage(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
    ReportWizardPalette p,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _StepHeader(
                  step: vm.step,
                  title: strings.reportStepLocation,
                  subtitle: strings.reportLocationPickerHelp,
                  compact: true,
                ),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(22),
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
                        left: 12,
                        right: 12,
                        bottom: 12,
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
    ReportWizardPalette p,
  ) {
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
    final deskColor = p.deskTint(category.desk);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StepHeader(
          step: vm.step,
          title: strings.reportReviewTitle,
          subtitle: strings.reportReviewEditHint,
        ),
        const SizedBox(height: 20),
        WizardGroupedCard(
          radius: 22,
          child: Column(
            children: [
              _ReviewRow(
                leadingIcon: category.icon,
                leadingTint: deskColor,
                label: strings.reportStepCategory,
                editKey: const Key('report-edit-category'),
                editLabel: strings.reportEdit,
                onEdit: () => vm.startEdit(2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.label(strings),
                      key: const Key('report-review-category'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: p.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      strings.languageCode == 'ne'
                          ? issueCategoryDeskLabelNepali(category.desk)
                          : issueCategoryDeskLabel(category.desk),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: p.muted,
                      ),
                    ),
                    if (vm.smartCaptureEnabled &&
                        vm.suggestionApplied &&
                        vm.suggestion != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 13,
                            color: p.yetiInk,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              strings.reportSmartCaptureReviewTag(
                                vm.suggestion!.confidencePercent,
                              ),
                              key: const Key('report-review-ai'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.yetiInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 0.75, thickness: 0.75, color: p.hairline),
              _ReviewRow(
                leadingIcon: Icons.photo_library_outlined,
                leadingTint: p.accent,
                label: strings.reportMediaLabel,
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
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        WizardGroupedCard(
          radius: 22,
          child: Column(
            children: [
              _ReviewRow(
                leadingIcon: Icons.notes_rounded,
                leadingTint: p.accent,
                label: strings.reportReviewDescription,
                editKey: const Key('report-edit-description'),
                editLabel: strings.reportEdit,
                onEdit: () => vm.startEdit(1),
                child: Text(
                  vm.description.text.trim(),
                  key: const Key('report-review-description'),
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.48,
                    fontWeight: FontWeight.w500,
                    color: p.ink,
                  ),
                ),
              ),
              if (vm.voiceNote != null) ...[
                Divider(height: 0.75, thickness: 0.75, color: p.hairline),
                _ReviewRow(
                  leadingIcon: Icons.graphic_eq_rounded,
                  leadingTint: p.accent,
                  label: strings.reportVoiceNoteTitle,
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
                      fontWeight: FontWeight.w600,
                      color: p.heading,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        WizardGroupedCard(
          radius: 22,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: _QuickTagsSection(vm: vm, strings: strings),
          ),
        ),
        const SizedBox(height: 16),
        WizardGroupedCard(
          radius: 22,
          child: _ReviewRow(
            leadingIcon: Icons.place_outlined,
            leadingTint: p.accent,
            label: strings.reportReviewLocation,
            editKey: const Key('report-edit-location'),
            editLabel: strings.reportEdit,
            onEdit: () => vm.startEdit(0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  wardLabel,
                  key: const Key('report-review-location'),
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.heading,
                  ),
                ),
                if (municipality.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    municipality,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: p.muted,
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
                    fontSize: 13,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: locationLine.isEmpty ? p.muted : p.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        WizardGroupedCard(
          radius: 22,
          child: Material(
            color: p.surface,
            child: SwitchListTile.adaptive(
              key: const Key('report-anonymous-toggle'),
              value: vm.postAnonymously,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 4,
              ),
              onChanged: vm.submitting ? null : vm.setPostAnonymously,
              secondary: Icon(
                Icons.visibility_off_rounded,
                size: 22,
                color: p.accent,
              ),
              title: Text(
                strings.postAnonymously,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: p.heading,
                ),
              ),
              subtitle: Text(
                strings.postAnonymouslyHint,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                  color: p.muted,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        _PrivacyNote(
          key: const Key('report-review-privacy'),
          title: strings.reportReviewPrivacyTitle,
          note: strings.reportReviewPrivacyNote,
        ),
      ],
    );
  }

  // ── Translucent bottom action bar ────────────────────────────────────────

  Widget _buildCta(
    BuildContext context,
    AppStrings strings,
    ReportIssueViewModel vm,
    ReportWizardPalette p,
  ) {
    final onReview = vm.step == ReportIssueViewModel.reviewStep;
    final canAct = vm.canContinue && !vm.submitting;

    return WizardFrostedSurface(
      border: Border(top: BorderSide(color: p.hairline, width: 0.75)),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 12, 20, 14),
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
              icon: onReview ? Icons.arrow_upward_rounded : null,
              height: 56,
              applePill: true,
              color: p.accentButton,
              foregroundColor: Colors.white,
              disabledColor: p.surfaceSecondary,
              disabledForegroundColor: p.muted,
              isLoading: false,
              onPressed: canAct
                  ? (onReview
                        ? () => _submit(context, vm)
                        : () => _continue(vm))
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular translucent chrome icon button used in the top navigation bar.
class _CircleChromeButton extends StatelessWidget {
  const _CircleChromeButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final enabled = onTap != null;
    final button = SizedBox(
      width: 44,
      height: 44,
      child: Center(
        child: Material(
          color: p.surfaceSecondary,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(icon, size: 18, color: enabled ? p.ink : p.muted),
            ),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Action sheet option row for the native iOS-style media picker sheet.
class _ActionSheetRow extends StatelessWidget {
  const _ActionSheetRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 20, color: p.accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.25,
                  color: p.heading,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Minimal four-segment progress track sitting just below the nav bar.
class _ThinProgressBar extends StatelessWidget {
  const _ThinProgressBar({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Row(
            children: [
              for (var i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    height: 4,
                    decoration: BoxDecoration(
                      color: i <= step ? p.accent : p.hairline,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean Apple-style step header: quiet eyebrow, crisp large title, 1-line subtitle.
class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.step,
    required this.title,
    required this.subtitle,
    this.compact = false,
  });

  final int step;
  final String title;
  final String subtitle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.reportStepOf(step + 1),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
            color: p.accent,
          ),
        ),
        SizedBox(height: compact ? 4 : 8),
        Text(
          title,
          style: TextStyle(
            fontSize: compact ? 25 : 30,
            height: 1.12,
            fontWeight: FontWeight.w700,
            letterSpacing: compact ? -0.7 : -0.9,
            color: p.heading,
          ),
        ),
        SizedBox(height: compact ? 4 : 8),
        Text(
          subtitle,
          maxLines: compact ? 2 : 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 13.5 : 15,
            height: 1.42,
            fontWeight: FontWeight.w500,
            color: p.muted,
          ),
        ),
      ],
    );
  }
}

/// Clean iOS grouped category row with 10%-tinted icon squircle and radio checkmark.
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
    final p = ReportWizardPalette.of(context);
    final tint = p.deskTint(category.desk);

    return WizardPressable(
      onTap: onTap,
      scale: 0.99,
      borderRadius: 20,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: selected
              ? p.accent.withValues(alpha: p.isDark ? 0.12 : 0.055)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: p.isDark ? 0.20 : 0.10),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(category.icon, size: 21, color: tint),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.22,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.25,
                      color: p.heading,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    deskLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: p.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              width: 24,
              height: 24,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? p.accentButton : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? p.accentButton : p.hairline,
                  width: selected ? 0 : 1.5,
                ),
              ),
              child: selected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 15,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Yeti AI card: analyzes the latest attached photo on demand.
///
/// Deliberately has no camera or gallery actions — adding photos belongs to
/// the attachment deck above — so the only action here is "Analyze with
/// Yeti AI".
class _YetiAnalysisCard extends StatefulWidget {
  const _YetiAnalysisCard({required this.strings, required this.vm});

  final AppStrings strings;
  final ReportIssueViewModel vm;

  @override
  State<_YetiAnalysisCard> createState() => _YetiAnalysisCardState();
}

class _YetiAnalysisCardState extends State<_YetiAnalysisCard> {
  static const _statusInterval = Duration(milliseconds: 1500);

  Timer? _statusTimer;
  int _statusIndex = 0;
  bool _wasScanning = false;
  bool? _reduceMotion;

  @override
  void initState() {
    super.initState();
    _wasScanning = widget.vm.scanning;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduceMotion != reduce) {
      _reduceMotion = reduce;
      _syncTicker();
    }
  }

  @override
  void didUpdateWidget(covariant _YetiAnalysisCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scanning = widget.vm.scanning;
    if (scanning != _wasScanning) {
      _wasScanning = scanning;
      if (scanning) {
        _statusIndex = 0;
        _syncTicker();
      } else {
        _stopTicker();
        unawaited(HapticFeedback.lightImpact());
      }
    }
  }

  @override
  void dispose() {
    _stopTicker();
    super.dispose();
  }

  void _syncTicker() {
    if (widget.vm.scanning && !(_reduceMotion ?? false)) {
      _statusTimer ??= Timer.periodic(_statusInterval, (_) {
        if (!mounted) return;
        setState(() => _statusIndex = (_statusIndex + 1) % 3);
      });
    } else {
      _stopTicker();
    }
  }

  void _stopTicker() {
    _statusTimer?.cancel();
    _statusTimer = null;
  }

  void _analyze() {
    if (!widget.vm.canAnalyzePhoto) return;
    HapticFeedback.selectionClick();
    widget.vm.scanAttachedPhoto();
  }

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final strings = widget.strings;
    final vm = widget.vm;
    final suggestion = vm.suggestion;
    final applied = vm.suggestionApplied && suggestion != null && !vm.scanning;
    final latestPhoto = vm.latestPhoto;
    final label = vm.category?.label(strings) ?? '';
    final statuses = [
      strings.reportYetiStatusReading,
      strings.reportYetiStatusMatching,
      strings.reportYetiStatusSummarizing,
    ];
    final statusText = statuses[_statusIndex % statuses.length];

    return Column(
      key: const Key('report-smart-capture'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const _YetiMark(size: 26),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.reportSmartCaptureTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: p.heading,
                ),
              ),
            ),
            if (applied)
              Icon(Icons.check_circle_rounded, size: 18, color: p.accent),
          ],
        ),
        if (vm.scanning) ...[
          const SizedBox(height: 6),
          Row(
            key: const Key('report-ai-scanning'),
            children: [
              const _YetiPulseOrb(size: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedSwitcher(
                      duration: (_reduceMotion ?? false)
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      child: Text(
                        statusText,
                        key: ValueKey(statusText),
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                          color: p.heading,
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      strings.reportSmartCaptureScanning,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: p.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ] else if (applied) ...[
          const SizedBox(height: 6),
          Text(
            strings.reportSmartCaptureSuggestion(
              label,
              suggestion.confidencePercent,
            ),
            key: const Key('report-ai-suggestion'),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.3,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: p.heading,
            ),
          ),
          const SizedBox(height: 5),
          _YetiConfidenceBar(confidence: suggestion.confidencePercent),
          const SizedBox(height: 8),
          Text(
            strings.reportSmartCaptureSeverity,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
              color: p.muted,
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final priority in ReportPriority.values)
                _AppleSelectablePill(
                  key: Key('report-ai-priority-${priority.key}'),
                  label: priority.label,
                  selected: vm.priority == priority,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    vm.setPriority(priority);
                  },
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            strings.reportSmartCaptureOverride,
            style: TextStyle(
              fontSize: 11,
              height: 1.3,
              fontWeight: FontWeight.w500,
              color: p.muted,
            ),
          ),
        ] else ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  vm.scanUnclear
                      ? strings.reportSmartCaptureUnclear
                      : (latestPhoto != null
                            ? strings.reportSmartCaptureHelp
                            : strings.reportYetiNeedsPhoto),
                  key: vm.scanUnclear ? const Key('report-ai-unclear') : null,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: vm.scanUnclear ? p.heading : p.muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _YetiAnalyzeButton(
                key: const Key('report-scan-attached'),
                label: strings.reportSmartCaptureScanPhoto,
                enabled: vm.canAnalyzePhoto,
                onTap: _analyze,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Yeti AI brand mark: glacier cyan → indigo squircle with a sparkle.
class _YetiMark extends StatelessWidget {
  const _YetiMark({this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: p.yetiGradient,
        borderRadius: BorderRadius.circular(size * 0.31),
        boxShadow: [
          BoxShadow(
            color: p.yetiIndigo.withValues(alpha: p.isDark ? 0.38 : 0.22),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Icon(
        Icons.auto_awesome_rounded,
        size: size * 0.50,
        color: Colors.white,
      ),
    );
  }
}

/// Confidence meter using the Yeti gradient.
class _YetiConfidenceBar extends StatelessWidget {
  const _YetiConfidenceBar({required this.confidence});

  final int confidence;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final target = confidence.clamp(0, 100) / 100.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 5,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: p.surfaceSecondary)),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: target),
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 520),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) {
                    return Container(
                      width: constraints.maxWidth * value,
                      decoration: BoxDecoration(
                        gradient: p.yetiGradient,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Breathing Yeti orb with soft pulse rings while a photo is analyzed.
class _YetiPulseOrb extends StatefulWidget {
  const _YetiPulseOrb({this.size = 58});

  final double size;

  @override
  State<_YetiPulseOrb> createState() => _YetiPulseOrbState();
}

class _YetiPulseOrbState extends State<_YetiPulseOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1900),
  );
  bool _running = false;
  bool? _reduceMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduceMotion == reduce) return;
    _reduceMotion = reduce;
    if (reduce) {
      _running = false;
      _controller.stop();
      _controller.value = 0;
    } else if (!_running) {
      _running = true;
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final reduce = _reduceMotion ?? false;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return CustomPaint(
              painter: _YetiOrbPainter(
                palette: p,
                progress: reduce ? 0 : _controller.value,
                reduceMotion: reduce,
              ),
              child: child,
            );
          },
          child: Center(
            child: Icon(
              Icons.auto_awesome_rounded,
              size: widget.size * 0.28,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _YetiOrbPainter extends CustomPainter {
  const _YetiOrbPainter({
    required this.palette,
    required this.progress,
    required this.reduceMotion,
  });

  final ReportWizardPalette palette;
  final double progress;
  final bool reduceMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final breath = reduceMotion
        ? 0.5
        : 0.5 - 0.5 * math.cos(progress * 2 * math.pi);

    // Soft outer glow.
    final glowRadius = radius * (0.86 + 0.10 * breath);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          palette.yetiCyan.withValues(alpha: 0.34),
          palette.yetiIndigo.withValues(alpha: 0.10),
          palette.yetiIndigo.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
    canvas.drawCircle(center, glowRadius, glowPaint);

    // Expanding pulse rings.
    if (!reduceMotion) {
      for (var i = 0; i < 2; i++) {
        final phase = (progress + i * 0.5) % 1.0;
        final ringRadius = radius * (0.42 + phase * 0.55);
        final alpha = (1 - phase) * 0.42;
        final ringPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = Color.lerp(
            palette.yetiCyan,
            palette.yetiIndigo,
            phase,
          )!.withValues(alpha: alpha);
        canvas.drawCircle(center, ringRadius, ringPaint);
      }
    } else {
      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = palette.yetiCyan.withValues(alpha: 0.32);
      canvas.drawCircle(center, radius * 0.68, ringPaint);
    }

    // Breathing core.
    final coreRadius = radius * (0.38 + 0.045 * breath);
    final coreRect = Rect.fromCircle(center: center, radius: coreRadius);
    final corePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [palette.yetiCyan, palette.yetiIndigo],
      ).createShader(coreRect);
    canvas.drawCircle(center, coreRadius, corePaint);

    // Glossy highlight.
    final highlightPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.32);
    canvas.drawCircle(
      Offset(center.dx - coreRadius * 0.28, center.dy - coreRadius * 0.34),
      coreRadius * 0.30,
      highlightPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _YetiOrbPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.reduceMotion != reduceMotion ||
        oldDelegate.palette != palette;
  }
}

/// The single Yeti AI action: analyze the latest attached photo on demand.
class _YetiAnalyzeButton extends StatelessWidget {
  const _YetiAnalyzeButton({
    super.key,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final radius = BorderRadius.circular(999);
    final fg = enabled ? Colors.white : p.muted;

    return Semantics(
      button: true,
      enabled: enabled,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: p.yetiIndigo.withValues(
                      alpha: p.isDark ? 0.40 : 0.24,
                    ),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: enabled ? p.yetiGradient : null,
              color: enabled ? null : p.surfaceSecondary,
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: enabled ? onTap : null,
                child: SizedBox(
                  height: 34,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome_rounded, size: 14, color: fg),
                        const SizedBox(width: 5),
                        Text(
                          label,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.1,
                            color: fg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean horizontal scrollable quick-tag pills.
class _QuickTagsSection extends StatelessWidget {
  const _QuickTagsSection({required this.vm, required this.strings});

  final ReportIssueViewModel vm;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final selected = vm.quickTags;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                strings.reportQuickTagsTitle,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  color: p.muted,
                ),
              ),
            ),
            Text(
              '${selected.length}/${ReportDraft.maxQuickTags}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: selected.length >= ReportDraft.maxQuickTags
                    ? p.accent
                    : p.muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          strings.reportQuickTagsHint,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.35,
            fontWeight: FontWeight.w500,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Builder(
            builder: (context) {
              final available = vm.availableQuickTags;
              return Row(
                children: [
                  for (var i = 0; i < available.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Builder(
                      builder: (context) {
                        final tag = available[i];
                        final isSelected = selected.contains(tag.label);
                        return _AppleSelectablePill(
                          key: Key('report-quick-tag-${tag.key}'),
                          label: tag.label,
                          selected: isSelected,
                          urgent: tag.flagsHighPriority,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            final ok = vm.toggleQuickTag(tag.label);
                            if (!ok) {
                              ScaffoldMessenger.of(context)
                                ..hideCurrentSnackBar()
                                ..showSnackBar(
                                  SnackBar(
                                    content: Text(strings.reportQuickTagsLimit),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                            }
                          },
                        );
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        if (vm.priority == ReportPriority.high) ...[
          const SizedBox(height: 10),
          Container(
            key: const Key('report-quick-tags-high-priority'),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: p.warning.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.priority_high_rounded, size: 14, color: p.warning),
                const SizedBox(width: 5),
                Text(
                  strings.reportQuickTagsUrgentNotice,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.warning,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AppleSelectablePill extends StatelessWidget {
  const _AppleSelectablePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.urgent = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final activeColor = urgent ? p.destructive : p.accent;
    final bg = selected
        ? activeColor.withValues(alpha: p.isDark ? 0.22 : 0.12)
        : p.surface;

    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? activeColor : p.hairline,
                width: selected ? 1.2 : 0.75,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  Icon(Icons.check_rounded, size: 14, color: activeColor),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? activeColor : p.ink,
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

/// Sleek Apple Voice Memos-style pill for recording and transcribing a note.
class _VoiceNotePill extends StatelessWidget {
  const _VoiceNotePill({required this.vm, required this.strings});

  final ReportIssueViewModel vm;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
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

    return WizardGroupedCard(
      key: const Key('report-voice-note'),
      radius: 22,
      borderColor: recording
          ? p.destructive.withValues(alpha: 0.45)
          : p.hairline,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(
              children: [
                if (recording)
                  _VoiceActionButton(
                    key: const Key('report-voice-note-stop'),
                    icon: Icons.stop_rounded,
                    color: p.destructive,
                    foreground: Colors.white,
                    onTap: () => unawaited(vm.stopVoiceNote()),
                  )
                else if (note == null)
                  _VoiceActionButton(
                    key: const Key('report-voice-note-record'),
                    icon: Icons.mic_rounded,
                    color: p.accentButton,
                    foreground: Colors.white,
                    onTap: () => unawaited(vm.startVoiceNote()),
                  )
                else
                  _VoiceActionButton(
                    key: const Key('report-voice-note-delete'),
                    icon: Icons.delete_outline_rounded,
                    color: p.surfaceSecondary,
                    foreground: p.muted,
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
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (recording) ...[
                            _VoiceWaveform(color: p.destructive),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: recording ? 0.2 : -0.25,
                                color: recording ? p.destructive : p.heading,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.3,
                          fontWeight: FontWeight.w500,
                          color: p.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!recording) ...[
                  const SizedBox(width: 8),
                  _LanguageSegmentedToggle(
                    selectedLanguage: vm.voiceLanguage,
                    enabled: !vm.transcribing && !vm.submitting,
                    nepaliLabel: strings.reportVoiceNoteLanguageNepali,
                    englishLabel: strings.reportVoiceNoteLanguageEnglish,
                    onSelect: vm.setVoiceLanguage,
                  ),
                ],
              ],
            ),
          ),
          if (vm.transcribing)
            LinearProgressIndicator(
              minHeight: 2.5,
              backgroundColor: p.surfaceSecondary,
              color: p.accent,
            ),
          if (!vm.transcribing && vm.hasTranscript) ...[
            Divider(height: 0.75, thickness: 0.75, color: p.hairline),
            Padding(
              key: const Key('report-voice-note-transcript'),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle_rounded, size: 16, color: p.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.reportVoiceNoteTranscriptReady,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          vm.voiceTranscript ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            fontWeight: FontWeight.w500,
                            color: p.ink,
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
            Divider(height: 0.75, thickness: 0.75, color: p.hairline),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      error,
                      key: const Key('report-voice-note-error'),
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: p.destructive,
                      ),
                    ),
                  ),
                  if (note != null)
                    TextButton(
                      key: const Key('report-voice-note-retry'),
                      onPressed: () => unawaited(vm.transcribeVoiceNote()),
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      child: Text(
                        strings.reportVoiceNoteRetry,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: p.accent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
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

class _LanguageSegmentedToggle extends StatelessWidget {
  const _LanguageSegmentedToggle({
    required this.selectedLanguage,
    required this.enabled,
    required this.nepaliLabel,
    required this.englishLabel,
    required this.onSelect,
  });

  final String selectedLanguage;
  final bool enabled;
  final String nepaliLabel;
  final String englishLabel;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.surfaceSecondary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegmentOption(
            key: const Key('report-voice-note-lang-ne'),
            label: nepaliLabel,
            selected: selectedLanguage == 'ne',
            enabled: enabled,
            onTap: () => onSelect('ne'),
          ),
          _SegmentOption(
            key: const Key('report-voice-note-lang-en'),
            label: englishLabel,
            selected: selectedLanguage == 'en',
            enabled: enabled,
            onTap: () => onSelect('en'),
          ),
        ],
      ),
    );
  }
}

class _SegmentOption extends StatelessWidget {
  const _SegmentOption({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? p.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? p.heading
                  : enabled
                  ? p.muted
                  : p.muted.withValues(alpha: 0.6),
            ),
          ),
        ),
      ),
    );
  }
}

class _VoiceWaveform extends StatefulWidget {
  const _VoiceWaveform({required this.color});

  final Color color;

  @override
  State<_VoiceWaveform> createState() => _VoiceWaveformState();
}

class _VoiceWaveformState extends State<_VoiceWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < 4; i++)
              Container(
                width: 2.5,
                height:
                    6 + 9 * (0.5 + 0.5 * math.sin((t + i * 0.25) * math.pi)),
                margin: const EdgeInsets.only(right: 2),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _VoiceActionButton extends StatelessWidget {
  const _VoiceActionButton({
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
          width: 38,
          height: 38,
          child: Icon(icon, size: 19, color: foreground),
        ),
      ),
    );
  }
}

/// Clean horizontal media strip with squircle thumbnails and a dashed "+ Add" tile.
class _MediaDeck extends StatelessWidget {
  const _MediaDeck({
    required this.media,
    required this.onAdd,
    required this.onRemove,
    required this.sectionLabel,
    required this.addLabel,
    required this.hint,
    required this.videoBadge,
    required this.counterLabel,
    required this.errorLabel,
  });

  final List<ReportMedia> media;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final String sectionLabel;
  final String addLabel;
  final String hint;
  final String videoBadge;
  final String counterLabel;
  final String? errorLabel;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    final canAdd =
        ReportMediaPolicy.canAddPhoto(media) ||
        ReportMediaPolicy.canAddVideo(media);
    final error = errorLabel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                sectionLabel,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.1,
                  color: p.muted,
                ),
              ),
            ),
            Text(
              error ?? counterLabel,
              key: const Key('report-media-counter'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: error == null ? FontWeight.w500 : FontWeight.w600,
                color: error == null ? p.muted : p.destructive,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (media.isEmpty)
          _EmptyCaptureCard(label: addLabel, hint: hint, onTap: onAdd)
        else
          SizedBox(
            height: 88,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  for (var index = 0; index < media.length; index++) ...[
                    if (index > 0) const SizedBox(width: 10),
                    _MediaThumb(
                      key: ValueKey('report-media-$index'),
                      media: media[index],
                      index: index,
                      videoBadge: videoBadge,
                      onRemove: () => onRemove(index),
                    ),
                  ],
                  if (canAdd) ...[
                    const SizedBox(width: 10),
                    _AddTile(label: addLabel, onTap: onAdd),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _EmptyCaptureCard extends StatelessWidget {
  const _EmptyCaptureCard({
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return WizardPressable(
      onTap: onTap,
      borderRadius: 20,
      child: Material(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          key: const Key('report-photo'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: CustomPaint(
            painter: DashedRRectPainter(
              color: p.accent.withValues(alpha: 0.32),
              radius: 20,
              strokeWidth: 1.2,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.add_a_photo_outlined,
                      size: 18,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.25,
                            color: p.heading,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: p.muted,
                          ),
                        ),
                      ],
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
    final p = ReportWizardPalette.of(context);
    final bytes = media.bytes;

    return SizedBox(
      width: 88,
      height: 88,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.surfaceSecondary,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: p.hairline, width: 0.75),
                ),
                child: media.isVideo || bytes == null
                    ? Container(
                        key: Key('report-video-$index'),
                        color: p.surfaceSecondary,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.play_circle_fill_rounded,
                              size: 28,
                              color: p.heading,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              videoBadge,
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                                color: p.muted,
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
                        width: 88,
                        height: 88,
                        fit: BoxFit.cover,
                      ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: _RemoveButton(
              key: Key('report-media-remove-$index'),
              onTap: onRemove,
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoveButton extends StatelessWidget {
  const _RemoveButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 36,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Center(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.62),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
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
    final p = ReportWizardPalette.of(context);

    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: const Key('report-photo'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: CustomPaint(
          painter: DashedRRectPainter(
            color: p.accent.withValues(alpha: 0.4),
            radius: 18,
            strokeWidth: 1.2,
          ),
          child: SizedBox(
            width: 88,
            height: 88,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.add_rounded, size: 21, color: p.accent),
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.accent,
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

/// Sleek frosted inset card displaying the resolved ward and address over the map.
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
    final p = ReportWizardPalette.of(context);

    return WizardFrostedSurface(
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: p.hairline, width: 0.75),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.place_rounded, size: 20, color: p.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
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
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.25,
                            color: p.heading,
                          ),
                        ),
                      ),
                      if (coordinates != null)
                        Text(
                          coordinates!,
                          key: const Key('report-coordinates'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: p.muted,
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
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: p.muted,
                      ),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    address.isNotEmpty
                        ? address
                        : strings.reportLocationPickerHelp,
                    key: const Key('report-location-address'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.38,
                      fontWeight: FontWeight.w500,
                      color: address.isNotEmpty ? p.ink : p.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Clean iOS grouped summary row with a subtle "Edit" text link.
class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.leadingIcon,
    required this.leadingTint,
    required this.label,
    required this.editKey,
    required this.editLabel,
    required this.onEdit,
    required this.child,
  });

  final IconData leadingIcon;
  final Color leadingTint;
  final String label;
  final Key editKey;
  final String editLabel;
  final VoidCallback onEdit;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 15),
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
                  color: leadingTint.withValues(alpha: p.isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(leadingIcon, size: 16, color: leadingTint),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.05,
                    color: p.muted,
                  ),
                ),
              ),
              TextButton(
                key: editKey,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onEdit();
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: Text(
                  editLabel,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          child,
        ],
      ),
    );
  }
}

/// Horizontal strip of attachments on the Review step.
class _ReviewMediaStrip extends StatelessWidget {
  const _ReviewMediaStrip({required this.media, required this.videoBadge});

  final List<ReportMedia> media;
  final String videoBadge;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    if (media.isEmpty) {
      return Text(videoBadge, style: TextStyle(fontSize: 12.5, color: p.muted));
    }

    return SizedBox(
      height: 76,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: [
            for (var index = 0; index < media.length; index++) ...[
              if (index > 0) const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: p.surfaceSecondary,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.hairline, width: 0.75),
                  ),
                  child: media[index].isVideo || media[index].bytes == null
                      ? Container(
                          key: Key('report-review-video-$index'),
                          color: p.surfaceSecondary,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.play_circle_fill_rounded,
                                size: 26,
                                color: p.heading,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                videoBadge,
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: p.muted,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Image.memory(
                          media[index].bytes!,
                          key: index == 0
                              ? const Key('report-review-photo')
                              : null,
                          width: 76,
                          height: 76,
                          fit: BoxFit.cover,
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Quiet privacy note card at the bottom of Review and Success.
class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({super.key, required this.title, required this.note});

  final String title;
  final String note;

  @override
  Widget build(BuildContext context) {
    final p = ReportWizardPalette.of(context);
    return WizardGroupedCard(
      radius: 16,
      color: p.surface,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline_rounded, size: 18, color: p.accent),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                    color: p.heading,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: p.muted,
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

/// Clean tracking code pill card with one-tap copy.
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
    final p = ReportWizardPalette.of(context);

    return WizardGroupedCard(
      key: const Key('report-tracking-card'),
      radius: 20,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: p.muted,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  code,
                  key: const Key('report-tracking-id'),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.6,
                    color: p.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: p.accentSoft,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  key: const Key('report-tracking-copy'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: onCopy,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.copy_rounded, size: 15, color: p.accent),
                        const SizedBox(width: 6),
                        Text(
                          copyLabel,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            hint,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.42,
              fontWeight: FontWeight.w500,
              color: p.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Calm Apple Pay-style confirmation: animated checkmark ring, tracking pill,
/// and quiet summary card.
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
    duration: const Duration(milliseconds: 650),
  );
  late final Animation<double> _ring = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.0, 0.72, curve: Curves.easeOutCubic),
  );
  late final Animation<double> _checkScale = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.45, 1.0, curve: Curves.easeOutBack),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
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
      SnackBar(
        content: Text(context.l10n.reportTrackingCopied),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final p = ReportWizardPalette.of(context);
    final report = widget.outcome.report;
    final queued = widget.outcome.queued;
    final ward = widget.ward;
    final ringColor = queued ? p.muted : p.accent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Center(
          child: SizedBox(
            width: 88,
            height: 88,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return CustomPaint(
                  painter: _CheckRingPainter(
                    progress: _ring.value,
                    color: ringColor,
                    trackColor: ringColor.withValues(alpha: 0.16),
                  ),
                  child: child,
                );
              },
              child: Center(
                child: ScaleTransition(
                  scale: _checkScale,
                  child: Icon(
                    queued ? Icons.cloud_off_rounded : Icons.check_rounded,
                    size: 38,
                    color: ringColor,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text(
          queued ? strings.reportQueuedTitle : strings.reportSubmittedTitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.7,
            color: p.heading,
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
            fontSize: 15,
            height: 1.45,
            fontWeight: FontWeight.w500,
            color: p.muted,
          ),
        ),
        const SizedBox(height: 26),
        _TrackingCard(
          code: report.trackingCode,
          label: strings.reportTrackingLabel,
          hint: strings.reportTrackingHint,
          copyLabel: strings.reportTrackingCopy,
          onCopy: () => _copyTrackingCode(report.trackingCode),
        ),
        const SizedBox(height: 14),
        WizardGroupedCard(
          radius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(report.category.icon, size: 18, color: p.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  report.category.label(strings),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.15,
                    color: p.heading,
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
        const SizedBox(height: 24),
        NsPrimaryButton(
          key: const Key('report-done'),
          label: strings.reportDone,
          height: 56,
          applePill: true,
          color: p.accentButton,
          foregroundColor: Colors.white,
          onPressed: widget.onDone,
        ),
      ],
    );
  }
}

class _CheckRingPainter extends CustomPainter {
  const _CheckRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.shortestSide - 4) / 2;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawCircle(center, radius, trackPaint);

    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CheckRingPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.color != color;
  }
}

/// Prominent high-contrast red Emergency Hazard toggle and mandatory 100 prompt
/// for life-threatening situations (US-37).
class _EmergencyHazardCard extends StatelessWidget {
  const _EmergencyHazardCard({
    required this.vm,
    required this.strings,
    this.compact = false,
  });

  final ReportIssueViewModel vm;
  final AppStrings strings;
  final bool compact;

  static const _red = Color(0xFFDC2626);
  static const _darkRed = Color(0xFF991B1B);

  Future<void> _dial100() async {
    final uri = Uri(scheme: 'tel', path: '100');
    try {
      await launchUrl(uri);
    } catch (_) {
      // Ignore on simulators / test harnesses without a dialer.
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = vm.isEmergency;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      key: const Key('report-emergency-card'),
      padding: compact
          ? const EdgeInsets.fromLTRB(10, 6, 4, 6)
          : const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: active
            ? _red.withValues(alpha: dark ? 0.20 : 0.10)
            : (dark
                  ? Colors.white.withValues(alpha: 0.04)
                  : _red.withValues(alpha: 0.05)),
        borderRadius: BorderRadius.circular(compact ? 18 : 20),
        border: Border.all(
          color: active ? _red : _red.withValues(alpha: dark ? 0.50 : 0.38),
          width: active ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: compact ? 30 : 38,
                height: compact ? 30 : 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _red,
                  borderRadius: BorderRadius.circular(compact ? 9 : 12),
                ),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.white,
                  size: compact ? 17 : 21,
                ),
              ),
              SizedBox(width: compact ? 9 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.reportEmergencyToggleTitle,
                      style: TextStyle(
                        fontSize: compact ? 14 : 15,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: _red,
                      ),
                    ),
                    if (compact)
                      Text(
                        strings.reportEmergencyToggleSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.25,
                          fontWeight: FontWeight.w500,
                          color: dark ? Colors.white70 : _darkRed,
                        ),
                      )
                    else ...[
                      const SizedBox(height: 2),
                      Text(
                        strings.reportEmergencyToggleSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                          color: dark ? Colors.white70 : _darkRed,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: compact ? 2 : 8),
              Switch.adaptive(
                key: const Key('report-emergency-toggle'),
                value: active,
                activeThumbColor: Colors.white,
                activeTrackColor: _red,
                materialTapTargetSize: compact
                    ? MaterialTapTargetSize.shrinkWrap
                    : null,
                onChanged: (value) {
                  HapticFeedback.mediumImpact();
                  vm.setEmergency(value);
                },
              ),
            ],
          ),
          if (active) ...[
            SizedBox(height: compact ? 6 : 12),
            Container(
              key: const Key('report-emergency-100-prompt'),
              padding: compact
                  ? const EdgeInsets.fromLTRB(10, 6, 6, 6)
                  : const EdgeInsets.fromLTRB(12, 10, 10, 10),
              decoration: BoxDecoration(
                color: _red,
                borderRadius: BorderRadius.circular(compact ? 12 : 14),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.phone_in_talk_rounded,
                    color: Colors.white,
                    size: compact ? 16 : 18,
                  ),
                  SizedBox(width: compact ? 6 : 8),
                  Expanded(
                    child: Text(
                      strings.reportEmergencyCallPrompt,
                      style: TextStyle(
                        fontSize: compact ? 12 : 13,
                        height: compact ? 1.3 : 1.35,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    key: const Key('report-emergency-call-100'),
                    onPressed: _dial100,
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: _red,
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 10 : 12,
                        vertical: compact ? 6 : 8,
                      ),
                      minimumSize: Size(44, compact ? 32 : 36),
                      shape: const StadiumBorder(),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      strings.reportEmergencyCall100,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
