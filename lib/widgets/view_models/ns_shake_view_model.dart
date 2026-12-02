import 'package:flutter/foundation.dart';

/// Controller that triggers a gentle horizontal damped-sine shake on errors.
class NsShakeController extends ChangeNotifier {
  int _triggerCount = 0;

  int get triggerCount => _triggerCount;

  void shake() {
    _triggerCount++;
    notifyListeners();
  }
}
