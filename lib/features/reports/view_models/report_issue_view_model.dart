import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import '../../../models/civic_report.dart';
import '../../../models/issue_category.dart';
import '../../../models/issue_suggestion.dart';
import '../../../models/report_media.dart';
import '../../../services/category_service.dart';
import '../../../services/issue_classifier_service.dart';
import '../../../services/location_service.dart';
import '../../../services/report_service.dart';
import '../../../services/ward_zone_service.dart';
import '../../../utils/image_compress.dart';

/// Result of an attachment pick.
enum MediaPickStatus { added, photoLimit, photoTooLarge, videoTooLarge, failed }

/// Owns the guided report wizard: the draft, its autosave, validation, media
/// picks, ward resolution for a pinned spot, and submission.
///
/// The view keeps the attachment sheet, navigation and messages, and reads the
/// state from here.
class ReportIssueViewModel extends ChangeNotifier {
  ReportIssueViewModel({
    ReportService? reportService,
    IssueClassifierService? classifier,
    this.imagePicker,
    this.initialCategory,
    this.ward,
    this.municipality,
    this.latitude,
    this.longitude,
    this.locationService = const LocationService(),
  }) : _service = reportService ?? ReportService.instance,
       _classifier = classifier ?? IssueClassifierService.instance,
       _ward = ward,
       _municipality = municipality,
       _latitude = latitude,
       _longitude = longitude {
    _locationSource = latitude == null ? null : ReportLocationSource.gps;
    description.addListener(_onDescriptionChanged);
  }

  /// Index of the review step: the wizard always ends here.
  static const reviewStep = 3;

  final ReportService _service;
  final IssueClassifierService _classifier;
  final ImagePicker? imagePicker;
  final IssueCategory? initialCategory;
  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;
  final LocationService locationService;

  final TextEditingController description = TextEditingController();

  IssueCategory? _category;
  List<ReportMedia> _media = const [];
  AiSuggestion? _suggestion;
  ReportPriority? _priority;
  bool _scanning = false;
  bool _suggestionApplied = false;
  bool _scanUnclear = false;

  /// Bumped whenever a scan is replaced or the wizard is cancelled, so a late
  /// answer cannot land on a form the citizen already moved on from.
  int _scanToken = 0;
  int _step = 0;
  int? _ward;
  String? _municipality;
  String? _addressLabel;
  double? _latitude;
  double? _longitude;
  String? _locationSource;
  bool _returnToReview = false;
  bool _loaded = false;
  bool _restored = false;
  bool _showErrors = false;
  bool _submitting = false;
  ReportOutcome? _outcome;
  bool _disposed = false;

  /// True while the address label is a landmark the citizen searched for, so
  /// reverse geocoding does not replace the name they picked.
  bool _labelFromSearch = false;

  IssueCategory? get category => _category;
  List<ReportMedia> get media => _media;
  int get step => _step;

  /// The classifier's last answer, shown until the wizard closes.
  AiSuggestion? get suggestion => _suggestion;

  /// True while the suggestion is what pre-filled the category.
  bool get suggestionApplied => _suggestionApplied;

  /// True while a photo is being read.
  bool get scanning => _scanning;

  /// True when the last photo could not be classified, so manual selection
  /// stands (US-24's fallback).
  bool get scanUnclear => _scanUnclear;

  /// Severity the report will carry; null until a suggestion or the citizen
  /// sets one, which the service files as `medium`.
  ReportPriority? get priority => _priority;

  /// Ward the wizard was opened with, kept for the success panel.
  int? get requestedWard => ward;
  int? get wardNumber => _ward;
  String? get municipalityName => _municipality;
  String? get addressLabel => _addressLabel;
  double? get latitudeValue => _latitude;
  double? get longitudeValue => _longitude;
  bool get loaded => _loaded;
  bool get restored => _restored;
  bool get showErrors => _showErrors;
  bool get submitting => _submitting;
  ReportOutcome? get outcome => _outcome;
  bool get returnToReview => _returnToReview;

  int get photoCount => ReportMediaPolicy.photoCount(_media);
  bool get hasPhoto => photoCount > 0;
  bool get canAddPhoto => ReportMediaPolicy.canAddPhoto(_media);
  bool get canAddVideo => ReportMediaPolicy.canAddVideo(_media);

  bool get descriptionValid =>
      description.text.trim().length >= ReportDraft.minDescriptionLength;

  bool get detailsValid => hasPhoto && descriptionValid;

  bool get canContinue => switch (_step) {
    0 => _category != null,
    1 => detailsValid,
    2 => true,
    _ => canSubmit,
  };

  /// The map is the location: whatever the pin sits on is saved, so filing only
  /// needs a category and the details.
  bool get canSubmit => _category != null && detailsValid;

  /// "27.71720, 85.32400" for the pinned spot, or null when it is not set.
  String? get coordinatesLabel {
    final lat = _latitude;
    final lon = _longitude;
    if (lat == null || lon == null) return null;
    return '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
  }

  /// Opens the wizard and routes a GPS spot.
  ///
  /// Reports are not drafted: nothing is written while the form is open, so
  /// leaving or closing the screen discards whatever was typed. A draft left
  /// on the device by an older build opens once and is then removed.
  void start() {
    unawaited(_loadDraft());
    CategoryService.instance.ensureLoaded();
    unawaited(_resolveZone());
  }

  /// Whether anything worth confirming before discarding has been entered.
  bool get hasContent =>
      _category != null ||
      description.text.trim().isNotEmpty ||
      _media.isNotEmpty;

  /// Throws away everything entered and leaves the wizard empty, then drops
  /// the stored draft so nothing survives the cancelled form.
  Future<void> cancel() async {
    _category = null;
    description.clear();
    _media = const [];
    _scanToken += 1;
    _suggestion = null;
    _suggestionApplied = false;
    _scanning = false;
    _scanUnclear = false;
    _priority = null;
    _step = 0;
    _ward = ward;
    _municipality = municipality;
    _addressLabel = null;
    _latitude = latitude;
    _longitude = longitude;
    _locationSource = latitude == null ? null : ReportLocationSource.gps;
    _labelFromSearch = false;
    _returnToReview = false;
    _showErrors = false;
    _restored = false;
    _outcome = null;
    notifyListeners();
    try {
      await _service.clearDraft();
    } catch (_) {
      // Nothing was stored, so there is nothing left to fail here.
    }
  }

  Future<void> _loadDraft() async {
    final draft = await _service.loadDraft();
    if (_disposed) return;

    if (draft != null && !draft.isEmpty) {
      _category = draft.category ?? initialCategory;
      description.text = draft.description;
      _media = List<ReportMedia>.of(draft.media);
      _priority = draft.priority;
      _suggestion = draft.aiSuggestion;
      _suggestionApplied =
          draft.aiSuggestion != null &&
          draft.category?.key == draft.aiSuggestion!.categoryKey;
      _ward = draft.ward ?? ward;
      _municipality = draft.municipality ?? municipality;
      _addressLabel = draft.locationLabel;
      _latitude = draft.latitude ?? latitude;
      _longitude = draft.longitude ?? longitude;
      _locationSource = draft.locationSource;
      _restored = true;
      _step = draft.resumeStep;
      _loaded = true;
      // Consume it: the stored copy must not survive another visit.
      unawaited(_service.clearDraft());
      notifyListeners();
      return;
    }

    _step = initialCategory == null ? 0 : 1;
    _loaded = true;
    notifyListeners();
  }

  /// Uses the activated ward boundaries to route the report, so a report filed
  /// from GPS is routed by the polygon it falls in.
  Future<void> _resolveZone() async {
    final lat = latitude;
    final lon = longitude;
    if (lat == null || lon == null || _ward != null) return;
    try {
      final zone = await WardZoneService.instance.resolve(
        latitude: lat,
        longitude: lon,
      );
      if (_disposed || zone == null) return;
      _ward = zone.ward;
      _municipality = zone.municipality.code;
      notifyListeners();
    } catch (_) {
      // Zones are best-effort; the saved location still routes the report.
    }
  }

  ReportDraft _snapshot({int? step}) => ReportDraft(
    category: _category,
    description: description.text,
    media: List<ReportMedia>.of(_media),
    ward: _ward ?? ward,
    municipality: _municipality ?? municipality,
    latitude: _latitude,
    longitude: _longitude,
    locationLabel: _addressLabel,
    locationSource: _locationSource,
    priority: _priority,
    aiSuggestion: _suggestion,
    step: step ?? _step,
  );

  void _onDescriptionChanged() {
    if (_disposed) return;
    notifyListeners();
  }

  void selectCategory(IssueCategory category) {
    final returning = _returnToReview;
    _category = category;
    // Changing the AI's answer is the citizen staying in control; the
    // suggestion is kept so the filed report records what was proposed.
    if (_suggestion != null && _suggestion!.categoryKey != category.key) {
      _suggestionApplied = false;
    }
    _step = returning ? reviewStep : 1;
    _returnToReview = false;
    _showErrors = false;
    notifyListeners();
  }

  /// Sets the severity the report will carry (the AI's pick, or the citizen's).
  void setPriority(ReportPriority priority) {
    if (_priority == priority) return;
    _priority = priority;
    notifyListeners();
  }

  /// Picks one photo, attaches it to the report and asks the classifier for a
  /// category and severity, so the photo chosen here is the report's photo and
  /// the citizen never has to pick it again.
  ///
  /// Returns the pick status; the suggestion arrives later through [suggestion]
  /// and never blocks the wizard.
  Future<MediaPickStatus> scanPhoto(ImageSource source) async {
    if (!canAddPhoto) return MediaPickStatus.photoLimit;
    if (_scanning) return MediaPickStatus.failed;

    final status = await pickPhotos(source);
    if (_disposed || status != MediaPickStatus.added) return status;

    final photo = _media.isEmpty ? null : _media.last;
    final bytes = photo?.bytes;
    if (bytes == null || bytes.isEmpty) return status;

    unawaited(_classify(bytes));
    return status;
  }

  /// Reads the photo already attached to the report, for the citizen who took
  /// the picture first and only then asked for a suggestion.
  void scanAttachedPhoto() {
    if (_scanning) return;
    final bytes = _media.isEmpty ? null : _media.last.bytes;
    if (bytes == null || bytes.isEmpty) return;
    unawaited(_classify(bytes));
  }

  Future<void> _classify(Uint8List bytes) async {
    final token = ++_scanToken;
    _scanning = true;
    _scanUnclear = false;
    notifyListeners();

    final catalogue = [
      for (final category in CategoryService.instance.catalog.value)
        if (category.active) category,
    ];
    final suggestion = await _classifier.classify(
      photo: bytes,
      categories: catalogue,
    );
    if (_disposed || token != _scanToken) return;

    _scanning = false;
    IssueCategory? match;
    for (final category in catalogue) {
      if (category.key == suggestion?.categoryKey) {
        match = category;
        break;
      }
    }
    if (suggestion == null || match == null) {
      // Blurry, unrelated or unanswered: manual selection is the answer.
      _scanUnclear = true;
      notifyListeners();
      return;
    }

    _suggestion = suggestion;
    _suggestionApplied = true;
    _priority = suggestion.severity;
    _category = match;
    _showErrors = false;
    _applySuggestedDescription(suggestion);
    notifyListeners();
  }

  /// Pre-fills "What is wrong?" with the model's short summary of the photo, so
  /// the citizen only has to read and adjust it. Words already typed are never
  /// replaced, and a scan without a summary leaves the field as it was.
  void _applySuggestedDescription(AiSuggestion suggestion) {
    final text = suggestion.description?.trim() ?? '';
    if (text.isEmpty) return;
    if (description.text.trim().isNotEmpty) return;
    description.text = text;
  }

  /// Jumps back to the step behind an inline review "Edit" button and remembers
  /// to come back to the review once that step is valid.
  void startEdit(int step) {
    _step = step;
    _showErrors = false;
    _returnToReview = true;
    notifyListeners();
  }

  void goToStep(int step) {
    _step = step;
    _showErrors = false;
    notifyListeners();
  }

  /// Moves back one step. Returns false at the first step, where the view
  /// closes the wizard instead.
  bool goBackStep() {
    if (_step == 0) return false;
    _returnToReview = false;
    goToStep(_step - 1);
    return true;
  }

  /// Advances the wizard. Returns false when the current step is incomplete.
  bool continueStep() {
    if (!canContinue) {
      _showErrors = true;
      notifyListeners();
      return false;
    }
    if (_returnToReview && _step < reviewStep) {
      _returnToReview = false;
      goToStep(reviewStep);
      return true;
    }
    _returnToReview = false;
    goToStep(_step + 1);
    return true;
  }

  /// Sends the report. Returns false when it could not be filed.
  /// True when the last submission was refused because the account behind this
  /// phone no longer exists (deleted by a super admin or in the console).
  bool _accountRemoved = false;
  bool get accountRemoved => _accountRemoved;

  Future<bool> submit() async {
    if (!canSubmit || _submitting) return false;
    _submitting = true;
    _showErrors = true;
    notifyListeners();

    ReportOutcome? outcome;
    try {
      outcome = await _service.submit(_snapshot(step: reviewStep));
    } on ReportRejectedException catch (error) {
      // The account behind this phone was deleted; the service has already
      // ended the session, and the screen explains what happened.
      _accountRemoved = error.code == 'account-deleted';
      outcome = null;
    } catch (_) {
      outcome = null;
    }
    if (_disposed) return false;

    _submitting = false;
    if (outcome == null) {
      notifyListeners();
      return false;
    }
    _outcome = outcome;
    notifyListeners();
    return true;
  }

  /// Records the spot the citizen moved the map to and reads its address.
  void onSpotPicked(({double latitude, double longitude}) spot) {
    if (_latitude == spot.latitude && _longitude == spot.longitude) return;
    _latitude = spot.latitude;
    _longitude = spot.longitude;
    _locationSource = ReportLocationSource.pin;
    // A new spot means a new place: the label follows the pin again.
    _labelFromSearch = false;
    notifyListeners();
    unawaited(_describeSpot(spot.latitude, spot.longitude));
  }

  /// Keeps the landmark the citizen searched for as the report's place.
  void onLandmarkSelected(String label) {
    final value = label.trim();
    if (value.isEmpty) return;
    _addressLabel = value;
    _labelFromSearch = true;
    notifyListeners();
  }

  /// Reverse geocodes the pinned spot, falling back to the published ward
  /// boundaries for routing.
  Future<void> _describeSpot(double lat, double lon) async {
    int? zoneWard;
    String? zoneMunicipality;
    try {
      final zone = await WardZoneService.instance.resolve(
        latitude: lat,
        longitude: lon,
      );
      if (zone != null) {
        zoneWard = zone.ward;
        zoneMunicipality = zone.municipality.code;
      }
    } catch (_) {
      // Boundaries are best-effort; the geocoder below still runs.
    }

    final described = await locationService.describe(lat, lon);
    if (_disposed || _latitude != lat || _longitude != lon) return;

    if (!_labelFromSearch &&
        described.label != null &&
        described.label!.isNotEmpty) {
      _addressLabel = described.label;
    }
    final ward = zoneWard ?? described.ward;
    if (ward != null) {
      _ward = ward;
    }
    final resolvedMunicipality = zoneMunicipality ?? described.municipality;
    if (resolvedMunicipality != null &&
        resolvedMunicipality.trim().isNotEmpty) {
      _municipality = resolvedMunicipality;
    }
    notifyListeners();
  }

  Future<MediaPickStatus> pickPhotos(ImageSource source) async {
    final remaining = ReportMediaPolicy.maxPhotos - photoCount;
    if (remaining <= 0) return MediaPickStatus.photoLimit;

    try {
      final picker = imagePicker ?? ImagePicker();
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
      if (picked.isEmpty || _disposed) return MediaPickStatus.failed;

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
      if (_disposed) return MediaPickStatus.failed;
      if (added.isEmpty) return MediaPickStatus.failed;

      _media = [..._media, ...added];
      _showErrors = false;
      notifyListeners();

      if (skipped) return MediaPickStatus.photoTooLarge;
      if (picked.length > remaining) return MediaPickStatus.photoLimit;
      return MediaPickStatus.added;
    } catch (_) {
      return MediaPickStatus.failed;
    }
  }

  Future<MediaPickStatus> pickVideo(ImageSource source) async {
    if (!ReportMediaPolicy.canAddVideo(_media)) {
      return MediaPickStatus.photoLimit;
    }
    try {
      final picker = imagePicker ?? ImagePicker();
      final picked = await picker.pickVideo(
        source: source,
        maxDuration: const Duration(seconds: ReportMediaPolicy.maxVideoSeconds),
      );
      if (picked == null || _disposed) return MediaPickStatus.failed;

      final length = await picked.length();
      if (!ReportMediaPolicy.videoFits(length)) {
        return MediaPickStatus.videoTooLarge;
      }
      if (_disposed) return MediaPickStatus.failed;

      _media = [
        ..._media,
        ReportMedia(
          kind: ReportMediaKind.video,
          name: picked.name.isEmpty ? picked.path : picked.name,
          path: picked.path,
        ),
      ];
      _showErrors = false;
      notifyListeners();
      return MediaPickStatus.added;
    } catch (_) {
      return MediaPickStatus.failed;
    }
  }

  void removeMediaAt(int index) {
    if (index < 0 || index >= _media.length) return;
    _media = [..._media]..removeAt(index);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    description.removeListener(_onDescriptionChanged);
    description.dispose();
    super.dispose();
  }
}
