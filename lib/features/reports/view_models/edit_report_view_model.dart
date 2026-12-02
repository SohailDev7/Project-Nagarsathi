import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';

import '../../../models/civic_report.dart';
import '../../../models/issue_category.dart';
import '../../../services/category_service.dart';
import '../../../services/report_service.dart';

/// Result of picking a replacement photo.
enum EditPhotoStatus { picked, tooLarge, failed, cancelled }

/// Result of saving an edit.
enum EditSaveStatus { saved, invalid, locked, failed }

/// Owns the edit-report form: the chosen category, replacement photo,
/// description and the save call.
class EditReportViewModel extends ChangeNotifier {
  EditReportViewModel({
    required this.report,
    ReportService? reportService,
    this.imagePicker,
  }) : _service = reportService ?? ReportService.instance {
    _category = report.category;
    description = TextEditingController(text: report.description);
    description.addListener(_notify);
  }

  static const _maxPhotoBytes = 8 * 1024 * 1024;

  final SubmittedReport report;
  final ReportService _service;
  final ImagePicker? imagePicker;

  late final TextEditingController description;
  late IssueCategory _category;
  Uint8List? _photo;
  bool _saving = false;
  bool _showErrors = false;
  bool _disposed = false;

  IssueCategory get category => _category;
  Uint8List? get photo => _photo;
  bool get saving => _saving;
  bool get showErrors => _showErrors;

  bool get descriptionValid =>
      description.text.trim().length >= ReportDraft.minDescriptionLength;

  bool get hasPhoto =>
      _photo != null ||
      (report.photoUrl?.isNotEmpty ?? false) ||
      (report.thumbnailUrl?.isNotEmpty ?? false);

  bool get dirty =>
      _photo != null ||
      _category != report.category ||
      description.text.trim() != report.description.trim();

  bool get canSave => dirty && descriptionValid && hasPhoto && !_saving;

  void start() {
    CategoryService.instance.ensureLoaded().whenComplete(_notify);
  }

  void selectCategory(IssueCategory category) {
    _category = category;
    notifyListeners();
  }

  Future<EditPhotoStatus> pickPhoto(ImageSource source) async {
    try {
      final picked = await (imagePicker ?? ImagePicker()).pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null || _disposed) return EditPhotoStatus.cancelled;
      final bytes = await picked.readAsBytes();
      if (_disposed) return EditPhotoStatus.cancelled;
      if (bytes.isEmpty || bytes.length > _maxPhotoBytes) {
        return EditPhotoStatus.tooLarge;
      }
      _photo = bytes;
      notifyListeners();
      return EditPhotoStatus.picked;
    } catch (_) {
      return EditPhotoStatus.failed;
    }
  }

  Future<EditSaveStatus> save() async {
    if (!canSave) {
      _showErrors = true;
      notifyListeners();
      return EditSaveStatus.invalid;
    }
    _saving = true;
    notifyListeners();
    try {
      await _service.editReport(
        id: report.id,
        category: _category,
        description: description.text,
        newPhotoBytes: _photo,
      );
      _saving = false;
      _notify();
      return EditSaveStatus.saved;
    } on ReportLockedException {
      _saving = false;
      _notify();
      return EditSaveStatus.locked;
    } catch (_) {
      _saving = false;
      _notify();
      return EditSaveStatus.failed;
    }
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    description.removeListener(_notify);
    description.dispose();
    super.dispose();
  }
}
