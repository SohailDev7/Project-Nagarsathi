import 'dart:async';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/civic_report.dart';
import '../models/issue_category.dart';
import '../models/report_media.dart';
import '../services/category_service.dart';
import '../services/report_service.dart';
import '../services/ward_zone_service.dart';
import '../theme/app_theme.dart';
import '../utils/image_compress.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';

/// Guided three-step report wizard: category, photos & details, review & send.
///
/// A report carries up to five photos and one short clip. Photos are downscaled
/// before they are stored, so several attachments still fit comfortably in the
/// saved draft. The draft is written to the device after every change, so an
/// interrupted filing (a call, a dead connection, closing the app) resumes
/// exactly where it stopped. A report that cannot be sent is queued on the
/// phone instead of being lost.
class ReportIssueScreen extends StatefulWidget {
  const ReportIssueScreen({
    super.key,
    this.reportService,
    this.imagePicker,
    this.initialCategory,
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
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

  @override
  State<ReportIssueScreen> createState() => _ReportIssueScreenState();
}

/// One row of the attachment sheet.
enum _MediaAction { cameraPhoto, galleryPhotos, cameraVideo, galleryVideo }

class _ReportIssueScreenState extends State<ReportIssueScreen> {
  late final ReportService _service;
  final _description = TextEditingController();

  IssueCategory? _category;
  List<ReportMedia> _media = const [];
  int? _ward;
  String? _municipality;

  int _step = 0;
  bool _loaded = false;
  bool _restored = false;
  bool _showErrors = false;
  bool _submitting = false;
  ReportOutcome? _outcome;
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _service = widget.reportService ?? ReportService.instance;
    _category = widget.initialCategory;
    _ward = widget.ward;
    _municipality = widget.municipality;
    _description.addListener(_onDescriptionChanged);
    _loadDraft();
    CategoryService.instance.ensureLoaded();
    _resolveZone();
  }

  /// Uses the activated ward boundaries to route the report, so a report
  /// filed from GPS is routed by the polygon it falls in. Boundaries are only
  /// consulted while no ward is known yet.
  Future<void> _resolveZone() async {
    final latitude = widget.latitude;
    final longitude = widget.longitude;
    if (latitude == null || longitude == null || _ward != null) return;
    try {
      final zone = await WardZoneService.instance.resolve(
        latitude: latitude,
        longitude: longitude,
      );
      if (!mounted || zone == null) return;
      setState(() {
        _ward = zone.ward;
        _municipality = zone.municipality.code;
      });
    } catch (_) {
      // Zones are best-effort; the saved location still routes the report.
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _description.removeListener(_onDescriptionChanged);
    if (_outcome == null && _loaded) {
      unawaited(_service.saveDraft(_snapshot()));
    }
    _description.dispose();
    super.dispose();
  }

  Future<void> _loadDraft() async {
    final draft = await _service.loadDraft();
    if (!mounted) return;

    if (draft != null && !draft.isEmpty) {
      setState(() {
        _category = draft.category ?? widget.initialCategory;
        _description.text = draft.description;
        _media = List<ReportMedia>.of(draft.media);
        _restored = true;
        _step = draft.resumeStep;
        _loaded = true;
      });
      return;
    }

    setState(() {
      _step = widget.initialCategory == null ? 0 : 1;
      _loaded = true;
    });
  }

  ReportDraft _snapshot({int? step}) => ReportDraft(
    category: _category,
    description: _description.text,
    media: List<ReportMedia>.of(_media),
    ward: _ward,
    municipality: _municipality,
    latitude: widget.latitude,
    longitude: widget.longitude,
    step: step ?? _step,
  );

  void _onDescriptionChanged() {
    if (!mounted) return;
    setState(() {});
    _saveDraftSoon();
  }

  void _saveDraftSoon() {
    if (_outcome != null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      if (_outcome != null) return;
      unawaited(_service.saveDraft(_snapshot()));
    });
  }

  void _saveDraftNow() {
    _saveTimer?.cancel();
    unawaited(_service.saveDraft(_snapshot()));
  }

  int get _photoCount => ReportMediaPolicy.photoCount(_media);

  bool get _hasPhoto => _photoCount > 0;

  bool get _detailsValid => _hasPhoto && _descriptionValid;

  bool get _descriptionValid =>
      _description.text.trim().length >= ReportDraft.minDescriptionLength;

  bool get _canContinue => switch (_step) {
    0 => _category != null,
    1 => _detailsValid,
    _ => _canSubmit,
  };

  bool get _canSubmit => _category != null && _detailsValid;

  void _selectCategory(IssueCategory category) {
    HapticFeedback.selectionClick();
    setState(() {
      _category = category;
      _step = 1;
      _showErrors = false;
    });
    _saveDraftNow();
  }

  void _goToStep(int step) {
    setState(() {
      _step = step;
      _showErrors = false;
    });
    _saveDraftNow();
  }

  void _goBack() {
    if (_step > 0) {
      _goToStep(_step - 1);
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _continue() {
    if (!_canContinue) {
      setState(() => _showErrors = true);
      return;
    }
    HapticFeedback.selectionClick();
    _goToStep(_step + 1);
  }

  Future<void> _submit() async {
    if (!_canSubmit || _submitting) return;
    // A pending debounce must not write the draft back after it is cleared.
    _saveTimer?.cancel();
    setState(() {
      _submitting = true;
      _showErrors = true;
    });

    ReportOutcome? outcome;
    try {
      outcome = await _service.submit(_snapshot(step: 2));
    } catch (_) {
      outcome = null;
    }
    if (!mounted) return;

    if (outcome == null) {
      setState(() => _submitting = false);
      _showMessage(context.l10n.reportSubmitFailed);
      return;
    }
    setState(() {
      _submitting = false;
      _outcome = outcome;
    });
  }

  /// Opens the attachment sheet, hiding the sources that are already used up.
  Future<void> _addMedia() async {
    final strings = context.l10n;
    final canAddPhoto = ReportMediaPolicy.canAddPhoto(_media);
    final canAddVideo = ReportMediaPolicy.canAddVideo(_media);
    if (!canAddPhoto && !canAddVideo) {
      _showMessage(strings.reportPhotoLimit);
      return;
    }

    final action = await showModalBottomSheet<_MediaAction>(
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
                strings.reportAddMedia,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: NsColors.of(context).heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                strings.reportMediaCounter(
                  _photoCount,
                  ReportMediaPolicy.maxPhotos,
                  ReportMediaPolicy.videoCount(_media),
                ),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: NsColors.of(context).muted,
                ),
              ),
              const SizedBox(height: 14),
              if (canAddPhoto) ...[
                _PhotoSourceTile(
                  icon: Icons.photo_camera_rounded,
                  label: strings.reportPhotoCamera,
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_MediaAction.cameraPhoto),
                ),
                const SizedBox(height: 10),
                _PhotoSourceTile(
                  icon: Icons.photo_library_rounded,
                  label: strings.reportChoosePhotos,
                  onTap: () =>
                      Navigator.of(sheetContext)
                          .pop(_MediaAction.galleryPhotos),
                ),
                const SizedBox(height: 10),
              ],
              if (canAddVideo) ...[
                _PhotoSourceTile(
                  icon: Icons.videocam_rounded,
                  label: strings.reportRecordVideo,
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_MediaAction.cameraVideo),
                ),
                const SizedBox(height: 10),
                _PhotoSourceTile(
                  icon: Icons.video_library_rounded,
                  label: strings.reportChooseVideo,
                  onTap: () =>
                      Navigator.of(sheetContext).pop(_MediaAction.galleryVideo),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;

    await switch (action) {
      _MediaAction.cameraPhoto => _pickPhotos(ImageSource.camera),
      _MediaAction.galleryPhotos => _pickPhotos(ImageSource.gallery),
      _MediaAction.cameraVideo => _pickVideo(ImageSource.camera),
      _MediaAction.galleryVideo => _pickVideo(ImageSource.gallery),
    };
  }

  Future<void> _pickPhotos(ImageSource source) async {
    final strings = context.l10n;
    final remaining =
        ReportMediaPolicy.maxPhotos - ReportMediaPolicy.photoCount(_media);
    if (remaining <= 0) {
      _showMessage(strings.reportPhotoLimit);
      return;
    }

    try {
      final picker = widget.imagePicker ?? ImagePicker();
      final List<XFile> picked;
      if (source == ImageSource.camera) {
        final shot = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: reportPhotoMaxDimension.toDouble(),
          imageQuality: 85,
        );
        picked = shot == null ? const <XFile>[] : <XFile>[shot];
      } else {
        picked = await picker.pickMultiImage(
          maxWidth: reportPhotoMaxDimension.toDouble(),
          imageQuality: 85,
          limit: remaining,
        );
      }
      if (picked.isEmpty || !mounted) return;

      final added = <ReportMedia>[];
      var skipped = false;
      for (final file in picked.take(remaining)) {
        final raw = await file.readAsBytes();
        if (raw.isEmpty) continue;
        final bytes = compressReportImage(raw);
        if (!ReportMediaPolicy.photoFits(bytes.length)) {
          skipped = true;
          continue;
        }
        added.add(
          ReportMedia(
            kind: ReportMediaKind.photo,
            name: file.name.isEmpty ? file.path : file.name,
            bytes: bytes,
          ),
        );
      }
      if (!mounted) return;
      if (added.isEmpty) {
        _showMessage(strings.reportPhotoFailed);
        return;
      }

      setState(() {
        _media = [..._media, ...added];
        _showErrors = false;
      });
      _saveDraftNow();

      if (skipped) {
        _showMessage(strings.reportPhotoTooLarge);
      } else if (picked.length > remaining) {
        _showMessage(strings.reportPhotoLimit);
      }
    } catch (_) {
      if (mounted) _showMessage(context.l10n.reportPhotoFailed);
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    final strings = context.l10n;
    if (!ReportMediaPolicy.canAddVideo(_media)) {
      _showMessage(strings.reportVideoLimit);
      return;
    }

    try {
      final picker = widget.imagePicker ?? ImagePicker();
      final picked = await picker.pickVideo(
        source: source,
        maxDuration: const Duration(seconds: ReportMediaPolicy.maxVideoSeconds),
      );
      if (picked == null || !mounted) return;

      final length = await picked.length();
      if (!ReportMediaPolicy.videoFits(length)) {
        if (mounted) _showMessage(strings.reportVideoTooLarge);
        return;
      }
      if (!mounted) return;

      setState(() {
        _media = [
          ..._media,
          ReportMedia(
            kind: ReportMediaKind.video,
            name: picked.name.isEmpty ? picked.path : picked.name,
            path: picked.path,
          ),
        ];
        _showErrors = false;
      });
      _saveDraftNow();
    } catch (_) {
      if (mounted) _showMessage(context.l10n.reportMediaFailed);
    }
  }

  void _removeMediaAt(int index) {
    if (index < 0 || index >= _media.length) return;
    setState(() {
      _media = [..._media]..removeAt(index);
    });
    _saveDraftNow();
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(strings),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 430),
                      child: _buildBody(strings),
                    ),
                  ),
                ),
              ),
              if (_outcome == null && _loaded) _buildActions(strings),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(AppStrings strings) {
    final tokens = NsColors.of(context);
    final done = _outcome != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 20, 4),
      child: Row(
        children: [
          NsBackButton(onPressed: () => Navigator.of(context).pop(done)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  done
                      ? strings.reportSubmittedTitle
                      : strings.reportWizardTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                    letterSpacing: -0.4,
                  ),
                ),
                if (!done)
                  Text(
                    strings.reportStepOf(_step + 1),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.muted,
                    ),
                  ),
              ],
            ),
          ),
          if (!done)
            NsChip(
              label: strings.reportTimeBadge,
              tone: NsChipTone.muted,
              compact: true,
              icon: Icons.timer_outlined,
            ),
        ],
      ),
    );
  }

  Widget _buildBody(AppStrings strings) {
    if (!_loaded) {
      return const SizedBox(
        height: 240,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final outcome = _outcome;
    if (outcome != null) {
      return _SuccessPanel(
        outcome: outcome,
        ward: widget.ward,
        onDone: () => Navigator.of(context).pop(true),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_restored) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: NsChip(
              label: strings.reportDraftRestored,
              tone: NsChipTone.sky,
              icon: Icons.restore_rounded,
              compact: true,
            ),
          ),
          const SizedBox(height: 12),
        ],
        _StepRail(
          current: _step,
          labels: [
            strings.reportStepCategory,
            strings.reportStepDetails,
            strings.reportStepReview,
          ],
        ),
        const SizedBox(height: 22),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOut,
          child: KeyedSubtree(
            key: ValueKey(_step),
            child: switch (_step) {
              0 => _buildCategoryStep(strings),
              1 => _buildDetailsStep(strings),
              _ => _buildReviewStep(strings),
            },
          ),
        ),
        if (_step > 0) ...[
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.cloud_done_outlined,
                size: 13,
                color: NsColors.of(context).muted,
              ),
              const SizedBox(width: 5),
              Text(
                strings.reportDraftSaved,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: NsColors.of(context).muted,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCategoryStep(AppStrings strings) {
    final tokens = NsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel(text: strings.reportSelectCategoryTitle, required: true),
        const SizedBox(height: 4),
        Text(
          strings.reportSelectCategoryHelp,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 14),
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
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.45,
              ),
              itemBuilder: (context, index) {
                final category = categories[index];
                return _CategoryCard(
                  key: Key('report-category-${category.key}'),
                  category: category,
                  label: category.label(strings),
                  selected: _category?.key == category.key,
                  onTap: () => _selectCategory(category),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildDetailsStep(AppStrings strings) {
    final tokens = NsColors.of(context);
    final photoMissing = !_hasPhoto;
    final descriptionMissing = !_descriptionValid;
    // The CTA stays disabled until the field is valid, so surface the reason as
    // soon as the citizen starts typing instead of waiting for a tap that the
    // disabled button would swallow.
    final showDescriptionError =
        descriptionMissing &&
        (_showErrors || _description.text.trim().isNotEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FieldLabel(text: strings.reportMediaLabel, required: true),
        const SizedBox(height: 8),
        _MediaEditor(
          media: _media,
          onAdd: _addMedia,
          onRemove: _removeMediaAt,
          addLabel: strings.reportAddMedia,
          videoBadge: strings.reportVideoBadge,
          counterLabel: strings.reportMediaCounter(
            _photoCount,
            ReportMediaPolicy.maxPhotos,
            ReportMediaPolicy.videoCount(_media),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          photoMissing && _showErrors
              ? strings.reportMediaMissing
              : strings.reportMediaHint,
          style: TextStyle(
            fontSize: 12,
            height: 1.35,
            fontWeight: FontWeight.w700,
            color: photoMissing && _showErrors
                ? Theme.of(context).colorScheme.error
                : tokens.muted,
          ),
        ),
        const SizedBox(height: 22),
        _FieldLabel(text: strings.reportDetailsLabel, required: true),
        const SizedBox(height: 8),
        TextField(
          key: const Key('report-description'),
          controller: _description,
          maxLength: ReportDraft.maxDescriptionLength,
          maxLines: 5,
          minLines: 4,
          textCapitalization: TextCapitalization.sentences,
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
            errorText: showDescriptionError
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
    );
  }

  Widget _buildReviewStep(AppStrings strings) {
    final tokens = NsColors.of(context);
    final category = _category;
    if (category == null) return const SizedBox.shrink();

    final photo = _media.where((item) => item.isPhoto).firstOrNull;
    final location = widget.ward == null
        ? strings.reportReviewNoLocation
        : '${strings.wardLabel('${widget.ward}')}'
              '${widget.municipality == null ? '' : ' · ${widget.municipality}'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldLabel(text: strings.reportReviewTitle, required: false),
        const SizedBox(height: 6),
        Text(
          strings.reportReviewHelp,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: tokens.border.withValues(alpha: 0.9),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (photo?.bytes != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        photo!.bytes!,
                        key: const Key('report-review-photo'),
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: tokens.surfaceSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        category.icon,
                        size: 26,
                        color: tokens.heading,
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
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
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          location,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          strings.reportMediaCounter(
                            _photoCount,
                            ReportMediaPolicy.maxPhotos,
                            ReportMediaPolicy.videoCount(_media),
                          ),
                          key: const Key('report-review-media'),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: tokens.hairline),
              const SizedBox(height: 12),
              Text(
                strings.reportReviewDescription,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _description.text.trim(),
                key: const Key('report-review-description'),
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActions(AppStrings strings) {
    final canAct = _canContinue && !_submitting;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Row(
            children: [
              if (_step > 0) ...[
                SizedBox(
                  width: 104,
                  child: NsOutlineButton(
                    label: strings.back,
                    height: 52,
                    onPressed: _submitting ? null : _goBack,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: NsPrimaryButton(
                  key: _step == 2
                      ? const Key('report-submit')
                      : const Key('report-continue'),
                  label: _step == 2 ? strings.reportSend : strings.reportNext,
                  icon: _step == 2
                      ? Icons.send_rounded
                      : Icons.arrow_forward_rounded,
                  isLoading: _submitting,
                  onPressed: canAct ? (_step == 2 ? _submit : _continue) : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepRail extends StatelessWidget {
  const _StepRail({required this.current, required this.labels});

  final int current;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < labels.length; index++)
          Expanded(
            child: Column(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: index < current
                        ? tokens.mint
                        : index == current
                        ? scheme.primary
                        : tokens.surfaceSoft,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: index <= current
                          ? scheme.primary.withValues(alpha: 0.7)
                          : tokens.border,
                      width: 1.4,
                    ),
                  ),
                  child: index < current
                      ? Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: tokens.accentText,
                        )
                      : Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: index == current
                                ? scheme.onPrimary
                                : tokens.muted,
                          ),
                        ),
                ),
                const SizedBox(height: 6),
                Text(
                  labels[index],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: index == current
                        ? FontWeight.w900
                        : FontWeight.w700,
                    color: index == current ? tokens.heading : tokens.muted,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text, required this.required});

  final String text;
  final bool required;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Row(
      children: [
        Flexible(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
              letterSpacing: -0.2,
            ),
          ),
        ),
        if (required) ...[
          const SizedBox(width: 3),
          Text(
            '*',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ],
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
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(
                    scheme.primary.withValues(alpha: isDark ? 0.22 : 0.16),
                    tokens.surface,
                  )
                : tokens.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? scheme.primary : tokens.border,
              width: selected ? 2.2 : 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selected ? tokens.mint : tokens.surfaceSoft,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  category.icon,
                  size: 18,
                  color: selected
                      ? tokens.accentText
                      : (isDark ? tokens.heading : AppColors.forest),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  size: 17,
                  color: Theme.of(context).colorScheme.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The attachment strip: one tile per picked file plus a tile that opens the
/// picker, and a caption telling the citizen how much room is left.
class _MediaEditor extends StatelessWidget {
  const _MediaEditor({
    required this.media,
    required this.onAdd,
    required this.onRemove,
    required this.addLabel,
    required this.videoBadge,
    required this.counterLabel,
  });

  final List<ReportMedia> media;
  final VoidCallback onAdd;
  final ValueChanged<int> onRemove;
  final String addLabel;
  final String videoBadge;
  final String counterLabel;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final canAdd =
        ReportMediaPolicy.canAddPhoto(media) ||
        ReportMediaPolicy.canAddVideo(media);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var index = 0; index < media.length; index++)
              _MediaThumb(
                key: ValueKey('report-media-$index'),
                media: media[index],
                index: index,
                videoBadge: videoBadge,
                onRemove: () => onRemove(index),
              ),
            if (canAdd) _AddMediaTile(label: addLabel, onTap: onAdd),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          counterLabel,
          key: const Key('report-media-counter'),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }
}

class _AddMediaTile extends StatelessWidget {
  const _AddMediaTile({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('report-photo'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          width: 92,
          height: 92,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.inputBorder, width: 1.4),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: tokens.mint,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.add_a_photo_rounded,
                  size: 17,
                  color: tokens.accentText,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  height: 1.2,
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
      width: 92,
      height: 92,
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
                            size: 30,
                            color: tokens.heading,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            videoBadge,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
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
                      width: 92,
                      height: 92,
                      fit: BoxFit.cover,
                    ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Material(
              color: Colors.black.withValues(alpha: 0.55),
              shape: const CircleBorder(),
              child: InkWell(
                key: Key('report-media-remove-$index'),
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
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

class _SuccessPanel extends StatelessWidget {
  const _SuccessPanel({
    required this.outcome,
    required this.ward,
    required this.onDone,
  });

  final ReportOutcome outcome;
  final int? ward;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final report = outcome.report;
    final queued = outcome.queued;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 26),
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: queued ? tokens.surfaceSoft : tokens.mint,
              shape: BoxShape.circle,
              border: Border.all(
                color: queued
                    ? tokens.border
                    : Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.5),
                width: 2,
              ),
            ),
            child: Icon(
              queued ? Icons.cloud_off_rounded : Icons.check_rounded,
              size: 38,
              color: queued ? tokens.muted : tokens.accentText,
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          queued ? strings.reportQueuedTitle : strings.reportSubmittedTitle,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w900,
            color: tokens.heading,
            letterSpacing: -0.6,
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
            fontSize: 13.5,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: tokens.muted,
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: tokens.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border, width: 1.2),
          ),
          child: Row(
            children: [
              Icon(report.category.icon, size: 19, color: tokens.heading),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  report.category.label(strings),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
              Text(
                report.id,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        NsPrimaryButton(
          key: const Key('report-done'),
          label: strings.reportDone,
          icon: Icons.check_rounded,
          onPressed: onDone,
        ),
      ],
    );
  }
}
