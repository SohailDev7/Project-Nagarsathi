import 'package:flutter/foundation.dart';

import '../model/issue_category.dart';
import '../repo/category_service.dart';

/// Owns the super-admin category catalogue and its write outcomes.
class CategoryManagementViewModel extends ChangeNotifier {
  CategoryManagementViewModel({CategoryService? service})
    : _service = service ?? CategoryService.instance;

  final CategoryService _service;
  String _savedMessage = '';
  String _saveFailedMessage = '';

  bool _busy = false;
  String? _message;
  bool _messageIsError = false;
  bool _disposed = false;

  bool get busy => _busy;
  String? get message => _message;
  bool get messageIsError => _messageIsError;

  List<IssueCategory> get categories => _service.catalog.value;
  int get activeCount => categories.where((category) => category.active).length;

  /// The subcategories under one parent group, in catalogue order.
  List<IssueCategory> forDesk(String desk) => _service.forDesk(desk);

  void start({
    required String savedMessage,
    required String saveFailedMessage,
  }) {
    _savedMessage = savedMessage;
    _saveFailedMessage = saveFailedMessage;
    load();
  }

  Future<void> load() async {
    await _service.load();
    _notify();
  }

  void showMessage(String message, {bool isError = false}) {
    _message = message;
    _messageIsError = isError;
    _notify();
  }

  Future<void> run(Future<void> Function() action) async {
    _busy = true;
    _notify();
    try {
      await action();
      _busy = false;
      _message = _savedMessage;
      _messageIsError = false;
      _notify();
    } on CategoryException catch (error) {
      _busy = false;
      _message = error.message;
      _messageIsError = true;
      _notify();
    } catch (_) {
      _busy = false;
      _message = _saveFailedMessage;
      _messageIsError = true;
      _notify();
    }
  }

  Future<void> add({
    required String enLabel,
    required String neLabel,
    required String desk,
    required String iconName,
  }) {
    return run(
      () => _service.add(
        enLabel: enLabel,
        neLabel: neLabel,
        desk: desk,
        iconName: iconName,
      ),
    );
  }

  Future<void> rename(
    IssueCategory category, {
    required String enLabel,
    required String neLabel,
  }) {
    return run(
      () => _service.rename(category, enLabel: enLabel, neLabel: neLabel),
    );
  }

  Future<void> setActive(IssueCategory category, bool active) {
    return run(() => _service.setActive(category, active));
  }

  /// Turns a whole parent group on or off.
  Future<void> setParentActive(String desk, bool active) {
    return run(() => _service.setParentActive(desk, active));
  }

  Future<void> resetToBuiltIns() {
    return run(_service.resetToBuiltIns);
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
