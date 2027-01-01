import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import '../model/civic_report.dart';
import '../repo/report_service.dart';

/// Result of picking the fresh photo for a re-open (US-41).
enum ReopenPhotoStatus { picked, tooLarge, failed, cancelled }

/// Result of submitting the re-open.
enum ReopenSaveStatus { saved, invalid, expired, failed }

/// Owns the US-41 re-open form: the fresh photo, the explanation and submit.
class ReopenReportViewModel extends ChangeNotifier {
  ReopenReportViewModel({
    required this.report,
    ReportService? reportService,
    this.imagePicker,
  }) : _service = reportService ?? ReportService.instance {
    explanation = TextEditingController();
    explanation.addListener(_notify);
  }

  static const maxPhotoBytes = 8 * 1024 * 1024;

  final SubmittedReport report;
  final ReportService _service;
  final ImagePicker? imagePicker;

  late final TextEditingController explanation;
  Uint8List? _photo;
  bool _saving = false;
  bool _showErrors = false;
  bool _disposed = false;
  String? _errorMessage;

  Uint8List? get photo => _photo;
  bool get saving => _saving;
  bool get showErrors => _showErrors;

  /// The reason the server gave for the last failed submit, if any.
  String? get errorMessage => _errorMessage;

  bool get explanationValid =>
      explanation.text.trim().length >=
      ReportService.minReopenExplanationLength;

  bool get hasPhoto => _photo != null;

  bool get canSubmit => hasPhoto && explanationValid && !_saving;

  /// Picks a fresh photo that shows the problem is still there.
  Future<ReopenPhotoStatus> pickPhoto(ImageSource source) async {
    try {
      final picked = await (imagePicker ?? ImagePicker()).pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null || _disposed) return ReopenPhotoStatus.cancelled;
      final bytes = await picked.readAsBytes();
      if (_disposed) return ReopenPhotoStatus.cancelled;
      if (bytes.isEmpty || bytes.length > maxPhotoBytes) {
        return ReopenPhotoStatus.tooLarge;
      }
      _photo = bytes;
      notifyListeners();
      return ReopenPhotoStatus.picked;
    } catch (_) {
      return ReopenPhotoStatus.failed;
    }
  }

  Future<ReopenSaveStatus> submit() async {
    if (!hasPhoto || !explanationValid) {
      _showErrors = true;
      notifyListeners();
      return ReopenSaveStatus.invalid;
    }
    _saving = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await _service.reopenReport(
        id: report.id,
        explanation: explanation.text,
        photoBytes: _photo!,
      );
      _saving = false;
      _notify();
      return ReopenSaveStatus.saved;
    } on ReportLockedException catch (error) {
      _saving = false;
      _errorMessage = error.message;
      _notify();
      return ReopenSaveStatus.expired;
    } on ReportActionException catch (error) {
      _saving = false;
      _errorMessage = error.message;
      _notify();
      return ReopenSaveStatus.failed;
    } catch (_) {
      _saving = false;
      _notify();
      return ReopenSaveStatus.failed;
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    explanation.removeListener(_notify);
    explanation.dispose();
    super.dispose();
  }
}
