import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import '../model/civic_report.dart';
import '../model/duplicate_report.dart';
import '../model/issue_category.dart';
import '../model/issue_suggestion.dart';
import '../model/report_media.dart';
import '../repo/category_service.dart';
import '../repo/issue_classifier_service.dart';
import '../repo/location_service.dart';
import '../repo/report_service.dart';
import '../repo/session_service.dart';
import '../repo/transcription_service.dart';
import '../repo/voice_recorder.dart';
import '../repo/ward_zone_service.dart';
import '../constants/image_compress.dart';

/// Result of an attachment pick.
enum MediaPickStatus { added, photoLimit, photoTooLarge, failed }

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
    this.voiceRecorder,
    TranscriptionService? transcriptionService,
    this.sessionService = const SessionService(),
  }) : _service = reportService ?? ReportService.instance,
       _classifier = classifier ?? IssueClassifierService.instance,
       transcription = transcriptionService ?? TranscriptionService(),
       _ward = ward,
       _municipality = municipality,
       _latitude = latitude,
       _longitude = longitude {
    _locationSource = latitude == null ? null : ReportLocationSource.gps;
    description.addListener(_onDescriptionChanged);
  }

  /// Index of the review step: the wizard always ends here.
  static const reviewStep = 3;

  /// Step 0: Location picker
  /// Step 1: Details & Media (photos, voice, description)
  /// Step 2: Category selection
  /// Step 3: Review & Submit

  final ReportService _service;
  final IssueClassifierService _classifier;
  final ImagePicker? imagePicker;
  final IssueCategory? initialCategory;
  final int? ward;
  final String? municipality;
  final double? latitude;
  final double? longitude;
  final LocationService locationService;

  /// Overridable for tests so no microphone plugin is touched.
  final ReportVoiceRecorder? voiceRecorder;

  /// Turns the recorded note into description text.
  final TranscriptionService transcription;

  /// Reads the opt-in Yeti AI (Smart Capture) preference from Settings.
  final SessionService sessionService;

  final TextEditingController description = TextEditingController();

  ReportVoiceRecorder? _recorderInstance;
  ReportVoiceRecorder get recorder =>
      voiceRecorder ?? (_recorderInstance ??= RecordPackageVoiceRecorder());

  IssueCategory? _category;
  List<ReportMedia> _media = const [];
  List<String> _quickTags = const [];
  AiSuggestion? _suggestion;
  ReportPriority? _priority;
  bool _isEmergency = false;
  bool _scanning = false;
  bool _suggestionApplied = false;
  bool _scanUnclear = false;
  bool _scanNotCivic = false;
  bool _scanFailed = false;
  bool _suggestionConfirmed = false;
  int? _scanMediaIndex;
  String? _feedbackVote;

  /// Off by default; the whole Yeti AI section stays hidden until the citizen
  /// turns it on in Settings.
  bool _smartCaptureEnabled = false;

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
  bool _anonymous = false;
  ReportOutcome? _outcome;
  List<NearbyReportMatch> _duplicates = const [];
  bool _checkingDuplicates = false;
  bool _duplicatePopupVisible = false;
  bool _skipDuplicateCheck = false;
  String? _upvotingReportId;
  bool _disposed = false;

  bool _recording = false;
  int _recordSeconds = 0;
  bool _transcribing = false;
  String? _voiceError;
  Timer? _recordTimer;

  /// Spoken language for the note. Whisper's own detection kept choosing
  /// English for Nepali takes, so the citizen states it here instead.
  String _voiceLanguage = 'ne';

  /// Exactly the text the current note wrote into the description, so removing
  /// the note can take its words back out without touching what the citizen
  /// typed themselves.
  String? _transcriptText;

  /// True while the address label is a landmark the citizen searched for, so
  /// reverse geocoding does not replace the name they picked.
  bool _labelFromSearch = false;

  IssueCategory? get category => _category;
  List<ReportMedia> get media => _media;
  List<String> get quickTags => List.unmodifiable(_quickTags);
  bool get canAddQuickTag => _quickTags.length < ReportDraft.maxQuickTags;

  /// Contextual preset quick tags for the currently selected category (US-23).
  List<ReportQuickTag> get availableQuickTags =>
      ReportQuickTag.forCategory(_category);

  /// True when the Emergency Hazard toggle is enabled (US-37).
  bool get isEmergency => _isEmergency;

  /// Restricted emergency category list when [isEmergency] is enabled (US-37).
  List<IssueCategory> get emergencyCategories => IssueCategory.emergencyHazards;

  int get step => _step;

  /// The classifier's last answer, shown until the wizard closes.
  AiSuggestion? get suggestion => _suggestion;

  /// True while the suggestion is what pre-filled the category.
  bool get suggestionApplied => _suggestionApplied;

  /// Whether the Yeti AI section is shown in the wizard.
  bool get smartCaptureEnabled => _smartCaptureEnabled;

  /// True while a photo is being read.
  bool get scanning => _scanning;

  /// True when the last photo could not be classified, so manual selection
  /// stands (US-24's fallback).
  bool get scanUnclear => _scanUnclear;

  /// True when the last photo does not look like a civic issue at all.
  bool get scanNotCivic => _scanNotCivic;

  /// True when the last scan failed, so the citizen can retry.
  bool get scanFailed => _scanFailed;

  /// True when a low-confidence best guess is waiting for the citizen's OK.
  bool get suggestionNeedsConfirm =>
      _suggestionApplied &&
      _suggestion != null &&
      _suggestion!.isBestGuess &&
      !_suggestionConfirmed;

  /// 'up' or 'down' after the citizen rated the current suggestion.
  String? get feedbackVote => _feedbackVote;

  /// Severity the report will carry; Emergency Hazard forces [ReportPriority.critical].
  ReportPriority get priority {
    if (_isEmergency) return ReportPriority.critical;
    return _quickTags.any(
          (tag) => ReportQuickTag.fromValue(tag)?.flagsHighPriority ?? false,
        )
        ? ReportPriority.high
        : (_priority ?? ReportPriority.medium);
  }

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

  /// True when the citizen chose to post this report anonymously (US-35).
  bool get postAnonymously => _anonymous;

  ReportOutcome? get outcome => _outcome;
  bool get returnToReview => _returnToReview;

  /// Open reports within 100 m of the pin with the same category (US-33).
  List<NearbyReportMatch> get duplicateMatches =>
      List.unmodifiable(_duplicates);

  /// True while the duplicate check is running.
  bool get checkingDuplicates => _checkingDuplicates;

  /// True when the "Possible Duplicate Found" popup should be open after the
  /// citizen tapped Send report.
  bool get showDuplicatePopup => _duplicatePopupVisible;

  /// Kept for callers that check whether a duplicate alert is due.
  bool get showDuplicateAlert => _duplicatePopupVisible;

  /// Id of the nearby report whose upvote is being saved, or null.
  String? get upvotingReportId => _upvotingReportId;

  int get photoCount => ReportMediaPolicy.photoCount(_media);
  bool get hasPhoto => photoCount > 0;
  bool get canAddPhoto => ReportMediaPolicy.canAddPhoto(_media);

  /// The newest attached still photo, skipping voice notes and videos, so
  /// Yeti AI always reads an actual image.
  ReportMedia? get latestPhoto {
    for (var i = _media.length - 1; i >= 0; i--) {
      final item = _media[i];
      final bytes = item.bytes;
      if (item.isPhoto && bytes != null && bytes.isNotEmpty) return item;
    }
    return null;
  }

  /// Index in [media] of the photo Yeti AI reads, or null for the newest.
  int? get scanMediaIndex => _scanMediaIndex;

  /// The photo Yeti AI reads next: the one the citizen picked, or the newest.
  ReportMedia? get scanTargetPhoto {
    final index = _scanMediaIndex;
    if (index != null && index >= 0 && index < _media.length) {
      final item = _media[index];
      if (item.isPhoto && (item.bytes?.isNotEmpty ?? false)) return item;
    }
    return latestPhoto;
  }

  /// True when Yeti AI has a photo it can analyze right now.
  bool get canAnalyzePhoto =>
      _smartCaptureEnabled && !_scanning && scanTargetPhoto != null;

  ReportMedia? get voiceNote => ReportMediaPolicy.voiceNote(_media);
  bool get canAddVoiceNote => ReportMediaPolicy.canAddVoiceNote(_media);

  /// True while the microphone is capturing the note.
  bool get recording => _recording;

  /// Whole seconds captured so far, for the live timer.
  int get recordSeconds => _recordSeconds;

  /// True while the note is being turned into text.
  bool get transcribing => _transcribing;

  /// Why the last voice-note action failed, as a short code the view turns into
  /// a localized line; null when everything is fine.
  String? get voiceError => _voiceError;

  /// `ne` or `en` — the language the note is transcribed in.
  String get voiceLanguage => _voiceLanguage;

  /// The text the attached note added to the description, or null.
  String? get voiceTranscript => _transcriptText;

  bool get hasTranscript => (_transcriptText ?? '').isNotEmpty;

  bool get descriptionValid =>
      description.text.trim().length >= ReportDraft.minDescriptionLength;

  bool get detailsValid => hasPhoto && descriptionValid;

  bool get canContinue => switch (_step) {
    0 => _latitude != null && _longitude != null, // Location is required
    1 => detailsValid, // Photos + description required
    2 => _category != null, // Category is required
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
    unawaited(_loadSmartCapture());
  }

  Future<void> _loadSmartCapture() async {
    final enabled = await sessionService.loadSmartCapture();
    if (_disposed) return;
    _smartCaptureEnabled = enabled;
    notifyListeners();
  }

  /// Whether anything worth confirming before discarding has been entered.
  bool get hasContent =>
      _anonymous ||
      _category != null ||
      description.text.trim().isNotEmpty ||
      _media.isNotEmpty ||
      _quickTags.isNotEmpty ||
      _isEmergency;

  /// Throws away everything entered and leaves the wizard empty, then drops
  /// the stored draft so nothing survives the cancelled form.
  Future<void> cancel() async {
    _category = null;
    description.clear();
    _media = const [];
    _quickTags = const [];
    _scanToken += 1;
    _suggestion = null;
    _suggestionApplied = false;
    _scanning = false;
    _scanUnclear = false;
    _scanNotCivic = false;
    _scanFailed = false;
    _suggestionConfirmed = false;
    _scanMediaIndex = null;
    _feedbackVote = null;
    _priority = null;
    _isEmergency = false;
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
    _anonymous = false;
    _outcome = null;
    _duplicates = const [];
    _checkingDuplicates = false;
    _duplicatePopupVisible = false;
    _skipDuplicateCheck = false;
    _upvotingReportId = null;
    _recordTimer?.cancel();
    _recordTimer = null;
    if (_recording) {
      _recording = false;
      unawaited(recorder.cancel());
    }
    _transcribing = false;
    _voiceError = null;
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
      _quickTags = List<String>.of(draft.quickTags);
      _priority = draft.selectedPriority;
      _isEmergency = draft.isEmergency;
      _suggestion = draft.aiSuggestion;
      _anonymous = draft.isAnonymous;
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

    // Always start at the location picker (step 0).
    _step = 0;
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
    quickTags: List<String>.of(_quickTags),
    ward: _ward ?? ward,
    municipality: _municipality ?? municipality,
    latitude: _latitude,
    longitude: _longitude,
    locationLabel: _addressLabel,
    locationSource: _locationSource,
    priority: _priority,
    aiSuggestion: _suggestion,
    isAnonymous: _anonymous,
    isEmergency: _isEmergency,
    step: step ?? _step,
  );

  /// Turns the "Post anonymously" toggle on or off (US-35).
  ///
  /// Disabled when [isEmergency] is true so emergency response teams can
  /// reach the reporter.
  void setPostAnonymously(bool value) {
    if (_isEmergency && value) return;
    if (_anonymous == value) return;
    _anonymous = value;
    notifyListeners();
  }

  /// Toggles Emergency Hazard mode (US-37).
  ///
  /// Restricts the category selection strictly to [IssueCategory.emergencyHazards]
  /// when enabled, clearing any incompatible category and disabling anonymous
  /// posting so contact info is available to response teams.
  void setEmergency(bool value) {
    if (_isEmergency == value) return;
    _isEmergency = value;
    if (_isEmergency) {
      _anonymous = false;
      if (_category != null && !IssueCategory.isEmergencyKey(_category!.key)) {
        _category = null;
        _quickTags = const [];
      }
      _suggestionApplied = false;
    } else {
      if (_category != null && IssueCategory.isEmergencyKey(_category!.key)) {
        _category = null;
        _quickTags = const [];
      }
    }
    notifyListeners();
  }

  void _onDescriptionChanged() {
    if (_disposed) return;
    _skipDuplicateCheck = false;
    notifyListeners();
  }

  /// Toggles a preset quick tag (US-23), enforcing [ReportDraft.maxQuickTags].
  ///
  /// Returns `true` if the tag was added or removed, or `false` if the maximum
  /// number of tags is already selected.
  bool toggleQuickTag(String tag) {
    final normalized = tag.trim();
    if (normalized.isEmpty) return false;
    final next = List<String>.of(_quickTags);
    if (next.contains(normalized)) {
      next.remove(normalized);
      _quickTags = next;
      notifyListeners();
      return true;
    }
    if (next.length >= ReportDraft.maxQuickTags) {
      return false;
    }
    next.add(normalized);
    _quickTags = next;
    notifyListeners();
    return true;
  }

  void selectCategory(IssueCategory category) {
    _category = category;
    // Drop any selected quick tags that don't belong to the new problem type.
    final allowed = ReportQuickTag.forCategory(category);
    final allowedLabels = {for (final tag in allowed) tag.label};
    final allowedKeys = {for (final tag in allowed) tag.key};
    _quickTags = _quickTags.where((raw) {
      if (allowedLabels.contains(raw)) return true;
      final parsed = ReportQuickTag.fromValue(raw);
      return parsed != null && allowedKeys.contains(parsed.key);
    }).toList();
    // Changing the AI's answer is the citizen staying in control; the
    // suggestion is kept so the filed report records what was proposed.
    if (_suggestion != null && _suggestion!.categoryKey != category.key) {
      _suggestionApplied = false;
    }
    // Category is the last step before the review, so a pick goes there.
    _step = reviewStep;
    _returnToReview = false;
    _showErrors = false;
    _skipDuplicateCheck = false;
    _duplicates = const [];
    _duplicatePopupVisible = false;
    notifyListeners();
  }

  /// Drops the picked subcategory when the citizen switches to another parent
  /// group, so a stale choice is never filed.
  void clearCategory() {
    if (_category == null) return;
    _category = null;
    _quickTags = const [];
    _suggestionApplied = false;
    notifyListeners();
  }

  /// Sets the severity the report will carry (the AI's pick, or the citizen's).
  void setPriority(ReportPriority priority) {
    if (_priority == priority) return;
    _priority = priority;
    notifyListeners();
  }

  /// Picks one photo, attaches it to the report and asks Yeti AI for a
  /// category and severity, so the photo chosen here is the report's photo and
  /// the citizen never has to pick it again.
  ///
  /// Kept for compatibility; the wizard now adds photos through the regular
  /// attachment flow and calls [scanAttachedPhoto] explicitly when ready.
  Future<MediaPickStatus> scanPhoto(ImageSource source) async {
    if (!_smartCaptureEnabled) return MediaPickStatus.failed;
    if (!canAddPhoto) return MediaPickStatus.photoLimit;
    if (_scanning) return MediaPickStatus.failed;

    final status = await pickPhotos(source);
    if (_disposed || status != MediaPickStatus.added) return status;

    final bytes = latestPhoto?.bytes;
    if (bytes == null || bytes.isEmpty) return status;

    unawaited(_classify(bytes));
    return status;
  }

  /// Picks which attached photo Yeti AI reads. A pending suggestion is dropped
  /// so an answer about another photo never stays on the form.
  void chooseScanPhoto(int mediaIndex) {
    if (mediaIndex < 0 || mediaIndex >= _media.length) return;
    if (!_media[mediaIndex].isPhoto) return;
    if (_scanMediaIndex == mediaIndex) return;
    _resetAnalysis();
    _scanMediaIndex = mediaIndex;
    notifyListeners();
  }

  /// Reads the chosen photo (or the newest one), for the citizen who added the
  /// picture first and then tapped "Analyze with Yeti AI".
  ///
  /// [language] is the app language, so the written summary matches the app.
  void scanAttachedPhoto({String language = 'en'}) {
    if (!_smartCaptureEnabled || _scanning) return;
    final bytes = scanTargetPhoto?.bytes;
    if (bytes == null || bytes.isEmpty) return;
    unawaited(_classify(bytes, language: language));
  }

  /// Drops any pending or finished analysis so a fresh photo never inherits an
  /// old suggestion.
  void _resetAnalysis() {
    _scanToken += 1;
    _scanning = false;
    _suggestion = null;
    _suggestionApplied = false;
    _scanUnclear = false;
    _scanNotCivic = false;
    _scanFailed = false;
    _suggestionConfirmed = false;
    _scanMediaIndex = null;
    _feedbackVote = null;
  }

  /// The citizen agrees with a low-confidence best guess.
  void confirmSuggestion() {
    if (_suggestion == null || _suggestionConfirmed) return;
    _suggestionConfirmed = true;
    notifyListeners();
  }

  /// Sends a quick thumbs up or down on the current suggestion. Tapping the
  /// same thumb again does nothing.
  void sendSuggestionFeedback(String vote) {
    final suggestion = _suggestion;
    if (suggestion == null || _scanning) return;
    if (vote != 'up' && vote != 'down') return;
    if (_feedbackVote == vote) return;
    _feedbackVote = vote;
    notifyListeners();
    unawaited(_classifier.sendFeedback(vote: vote, suggestion: suggestion));
  }

  Future<void> _classify(Uint8List bytes, {String language = 'en'}) async {
    final token = ++_scanToken;
    _scanning = true;
    _scanUnclear = false;
    _scanNotCivic = false;
    _scanFailed = false;
    _suggestionConfirmed = false;
    _feedbackVote = null;
    notifyListeners();

    final catalogue = _isEmergency
        ? emergencyCategories
        : [
            for (final category in CategoryService.instance.catalog.value)
              if (category.active) category,
          ];

    // Build location hint from address label and ward
    String? locationHint;
    try {
      if (_addressLabel != null && _addressLabel!.trim().isNotEmpty) {
        locationHint = _addressLabel!.trim();
        if (_ward != null) {
          locationHint = '$locationHint, Ward $_ward';
        }
      } else if (_ward != null) {
        locationHint = 'Ward $_ward';
      }
    } catch (_) {
      // Fall back to no location hint if building fails
      locationHint = null;
    }

    final result = await _classifier.classify(
      photo: bytes,
      categories: catalogue,
      quickTags: ReportQuickTag.values,
      language: language,
      location: locationHint,
      latitude: _latitude,
      longitude: _longitude,
    );
    if (_disposed || token != _scanToken) return;

    _scanning = false;
    switch (result.status) {
      case AiScanStatus.failed:
        _scanFailed = true;
        notifyListeners();
        return;
      case AiScanStatus.notCivic:
        _scanNotCivic = true;
        notifyListeners();
        return;
      case AiScanStatus.unclear:
        _scanUnclear = true;
        notifyListeners();
        return;
      case AiScanStatus.suggestion:
        break;
    }

    final suggestion = result.suggestion;
    IssueCategory? match;
    for (final category in catalogue) {
      if (category.key == suggestion?.categoryKey) {
        match = category;
        break;
      }
    }
    if (suggestion == null || match == null) {
      // Blurry or unanswered: manual selection is the answer.
      _scanUnclear = true;
      notifyListeners();
      return;
    }

    _suggestion = suggestion;
    _suggestionApplied = true;
    _suggestionConfirmed = suggestion.isConfident;
    _priority = suggestion.severity;
    _category = match;
    _showErrors = false;
    _applySuggestedDescription(suggestion);
    _applySuggestedQuickTags(suggestion, match);
    notifyListeners();
  }

  /// Adds the quick tags the model read from the photo, but only the ones the
  /// chosen category offers and never more than the wizard allows.
  void _applySuggestedQuickTags(AiSuggestion suggestion, IssueCategory match) {
    if (suggestion.quickTagKeys.isEmpty) return;
    final allowed = {
      for (final tag in ReportQuickTag.forCategory(match)) tag.key: tag.label,
    };
    final next = List<String>.of(_quickTags);
    for (final key in suggestion.quickTagKeys) {
      final label = allowed[key];
      if (label == null || next.contains(label)) continue;
      if (next.length >= ReportDraft.maxQuickTags) break;
      next.add(label);
    }
    if (next.length != _quickTags.length) _quickTags = next;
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
    _skipDuplicateCheck = false;
    _duplicates = const [];
    _duplicatePopupVisible = false;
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

    if (!_skipDuplicateCheck) {
      final matches = await _findNearbyDuplicates();
      if (_disposed) return false;
      if (matches.isNotEmpty) {
        _submitting = false;
        _duplicates = matches;
        _duplicatePopupVisible = true;
        notifyListeners();
        return false;
      }
      _duplicates = const [];
    }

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

  /// Asks the service for open reports near the pin that look like the draft
  /// (US-33). Called when the citizen taps Send report, before anything is
  /// filed, so a duplicate shows the popup instead of being submitted.
  Future<List<NearbyReportMatch>> _findNearbyDuplicates() async {
    final category = _category;
    final lat = _latitude;
    final lon = _longitude;
    if (category == null || lat == null || lon == null) return const [];

    final text = description.text.trim();
    _checkingDuplicates = true;
    notifyListeners();

    List<NearbyReportMatch> matches;
    try {
      matches = await _service.nearbyReports(
        latitude: lat,
        longitude: lon,
        category: category,
        description: text,
        ward: _ward,
        place: _addressLabel,
      );
    } catch (_) {
      matches = const [];
    }
    _checkingDuplicates = false;
    return matches;
  }

  /// Closes the duplicate popup without choosing an action, so tapping Send
  /// report again checks once more.
  void closeDuplicatePopup() {
    if (!_duplicatePopupVisible) return;
    _duplicatePopupVisible = false;
    notifyListeners();
  }

  /// Hides the duplicate popup and lets the citizen file this as a separate
  /// report on the next Send tap.
  void dismissDuplicateAlert() {
    _skipDuplicateCheck = true;
    _duplicatePopupVisible = false;
    notifyListeners();
  }

  /// One-tap "Upvote Existing Report": supports [report] instead of filing a
  /// duplicate. Returns false when the vote could not be saved.
  Future<bool> upvoteExisting(SubmittedReport report) async {
    if (_upvotingReportId != null) return false;
    _upvotingReportId = report.id;
    notifyListeners();

    var supported = false;
    try {
      final uid = _service.currentUserId;
      if (uid != null && report.isLikedBy(uid)) {
        supported = true;
      } else {
        // `liked: false` means the citizen is not in likedBy yet, so setLiked
        // adds them with one arrayUnion.
        await _service.setLiked(report.id, liked: false);
        supported = true;
      }
    } catch (_) {
      supported = false;
    }
    if (_disposed) return supported;
    _upvotingReportId = null;
    if (supported) {
      _duplicates = const [];
      _duplicatePopupVisible = false;
      _skipDuplicateCheck = false;
      try {
        await _service.clearDraft();
      } catch (_) {
        // Nothing stored, nothing to clear.
      }
    }
    notifyListeners();
    return supported;
  }

  /// Records the spot the citizen moved the map to and reads its address.
  void onSpotPicked(({double latitude, double longitude}) spot) {
    if (_latitude == spot.latitude && _longitude == spot.longitude) return;
    _latitude = spot.latitude;
    _longitude = spot.longitude;
    _locationSource = ReportLocationSource.pin;
    // A new spot means a new place: the label follows the pin again.
    _labelFromSearch = false;
    _skipDuplicateCheck = false;
    _duplicates = const [];
    _duplicatePopupVisible = false;
    notifyListeners();
    unawaited(_describeSpot(spot.latitude, spot.longitude));
  }

  /// Keeps the landmark the citizen searched for as the report's place.
  void onLandmarkSelected(String label) {
    final value = label.trim();
    if (value.isEmpty) return;
    _addressLabel = value;
    _labelFromSearch = true;
    _skipDuplicateCheck = false;
    _duplicates = const [];
    _duplicatePopupVisible = false;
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
      _resetAnalysis();
      notifyListeners();

      if (skipped) return MediaPickStatus.photoTooLarge;
      if (picked.length > remaining) return MediaPickStatus.photoLimit;
      return MediaPickStatus.added;
    } catch (_) {
      return MediaPickStatus.failed;
    }
  }

  void removeMediaAt(int index) {
    if (index < 0 || index >= _media.length) return;
    final removed = _media[index];
    _media = [..._media]..removeAt(index);
    if (removed.isVoice) {
      _removeTranscriptText();
      _voiceError = null;
      _transcribing = false;
    }
    if (removed.isPhoto) {
      // A suggestion about a picture that is no longer attached is stale.
      _resetAnalysis();
    }
    notifyListeners();
  }

  // ── Voice note ───────────────────────────────────────────────────

  /// Picks the language the next take (or retry) is written out in.
  void setVoiceLanguage(String code) {
    final next = code == 'en' ? 'en' : 'ne';
    if (next == _voiceLanguage) return;
    _voiceLanguage = next;
    notifyListeners();
  }

  /// Asks for the microphone and starts a take.
  ///
  /// Returns false when the permission was refused, the recorder failed, or a
  /// note is already attached.
  Future<bool> startVoiceNote() async {
    if (_recording || _submitting || !canAddVoiceNote) return false;
    _voiceError = null;
    try {
      if (!await recorder.hasPermission()) {
        _voiceError = 'permission';
        notifyListeners();
        return false;
      }
      await recorder.start();
    } catch (_) {
      _voiceError = 'recordFailed';
      notifyListeners();
      return false;
    }
    if (_disposed) return false;

    _recording = true;
    _recordSeconds = 0;
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed || !_recording) return;
      _recordSeconds += 1;
      notifyListeners();
      // The service only accepts a minute, so the take stops itself there.
      if (_recordSeconds >= ReportMediaPolicy.maxVoiceSeconds) {
        unawaited(stopVoiceNote());
      }
    });
    notifyListeners();
    return true;
  }

  /// Stops the take, attaches the audio, and starts transcribing it.
  Future<void> stopVoiceNote() async {
    if (!_recording) return;
    _recordTimer?.cancel();
    _recordTimer = null;
    _recording = false;
    final elapsed = _recordSeconds;
    notifyListeners();

    RecordedVoiceNote? note;
    try {
      note = await recorder.stop();
    } catch (_) {
      note = null;
    }
    if (_disposed) return;
    if (note == null) {
      _voiceError = 'recordFailed';
      notifyListeners();
      return;
    }

    final seconds = note.duration.inSeconds > 0
        ? note.duration.inSeconds
        : elapsed;
    // A new take replaces the attached note, so its old words go with it.
    _removeTranscriptText();
    _media = [
      ..._media.where((item) => !item.isVoice),
      ReportMedia(
        kind: ReportMediaKind.voice,
        name: 'voice-note.wav',
        path: note.path,
        durationSeconds: seconds < 1 ? 1 : seconds,
      ),
    ];
    _showErrors = false;
    notifyListeners();

    unawaited(transcribeVoiceNote(note.bytes));
  }

  /// Turns the attached note into text and appends it to the description.
  ///
  /// Public so the UI can offer a retry after a failed transcription. The text
  /// lands in the normal description field, where the citizen can edit or clear
  /// it before sending.
  Future<void> transcribeVoiceNote([Uint8List? audio]) async {
    if (_transcribing) return;
    final bytes = audio ?? await _readVoiceBytes();
    if (_disposed) return;
    if (bytes == null) {
      _voiceError = 'recordFailed';
      notifyListeners();
      return;
    }

    _transcribing = true;
    _voiceError = null;
    notifyListeners();
    try {
      final result = await transcription.transcribe(
        bytes,
        languageCode: _voiceLanguage == 'en'
            ? TranscriptionService.english
            : TranscriptionService.nepali,
        alternativeLanguageCode: _voiceLanguage == 'en'
            ? TranscriptionService.nepali
            : TranscriptionService.english,
      );
      if (_disposed) return;
      if (result.isEmpty) {
        _voiceError = 'empty';
      } else {
        _appendTranscript(result.text);
      }
    } on TranscriptionException catch (error) {
      _voiceError = error.code;
    } catch (_) {
      _voiceError = 'failed';
    }
    if (_disposed) return;
    _transcribing = false;
    notifyListeners();
  }

  /// Throws the attached note, its transcript and its audio file away.
  ///
  /// Only text this note wrote is removed: anything the citizen typed stays,
  /// and an edited transcript is left alone because it no longer matches.
  void removeVoiceNote() {
    final path = voiceNote?.path;
    _media = [..._media.where((item) => !item.isVoice)];
    _removeTranscriptText();
    _voiceError = null;
    _transcribing = false;
    notifyListeners();
    if (path != null && path.isNotEmpty) unawaited(_deleteFile(path));
  }

  Future<Uint8List?> _readVoiceBytes() async {
    final path = voiceNote?.path;
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// Appends the transcript to whatever the citizen already wrote, keeping the
  /// field inside its length limit.
  ///
  /// A retry first takes out the words the previous attempt added, so the note
  /// never stacks two transcripts on top of each other.
  void _appendTranscript(String text) {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    _removeTranscriptText();

    final existing = description.text.trimRight();
    final prefix = existing.isEmpty ? '' : '$existing\n';
    final room = ReportDraft.maxDescriptionLength - prefix.length;
    if (room <= 0) return;

    final inserted = cleaned.length > room
        ? cleaned.substring(0, room).trimRight()
        : cleaned;
    if (inserted.isEmpty) return;

    description.text = '$prefix$inserted';
    _transcriptText = inserted;
  }

  /// Takes this note's transcript back out of the description, leaving every
  /// other word where it is.
  void _removeTranscriptText() {
    final appended = _transcriptText;
    _transcriptText = null;
    if (appended == null || appended.isEmpty) return;
    final current = description.text;
    if (!current.contains(appended)) return;
    final next = current
        .replaceFirst(appended, '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    description.text = next;
  }

  static Future<void> _deleteFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // A temp file that cannot be removed is harmless.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _recordTimer?.cancel();
    _recordTimer = null;
    final instance = _recorderInstance;
    if (instance != null) {
      if (_recording) unawaited(instance.cancel());
      unawaited(instance.dispose());
    }
    description.removeListener(_onDescriptionChanged);
    description.dispose();
    super.dispose();
  }
}
