import 'package:flutter/foundation.dart';

import '../../../services/report_service.dart';

/// Owns the queue of reports waiting to be sent from this phone.
class OfflineReportsViewModel extends ChangeNotifier {
  OfflineReportsViewModel({ReportService? service})
    : _service = service ?? ReportService.instance;

  final ReportService _service;

  List<QueuedReport> _items = const [];
  bool _loading = true;
  bool _sending = false;
  bool _disposed = false;

  List<QueuedReport> get items => _items;
  bool get loading => _loading;
  bool get sending => _sending;

  void start() {
    load();
  }

  Future<void> load() async {
    final items = await _service.pendingReports();
    if (_disposed) return;
    _items = items;
    _loading = false;
    notifyListeners();
  }

  /// Sends what is queued. Returns how many reports went out; null when the
  /// send was skipped because the queue was empty or already being sent.
  Future<int?> sendNow() async {
    if (_sending || _items.isEmpty) return null;
    _sending = true;
    notifyListeners();

    final sent = await _service.flushPending();
    await load();
    if (_disposed) return sent;

    _sending = false;
    notifyListeners();
    return sent;
  }

  Future<void> remove(String reportId) async {
    await _service.removePending(reportId);
    await load();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
