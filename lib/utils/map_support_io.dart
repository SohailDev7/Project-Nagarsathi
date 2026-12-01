import 'dart:io';

/// Desktop and mobile builds register the native MapLibre plugin; the Flutter
/// test host does not.
bool get mapRenderingSupported {
  if (Platform.environment['FLUTTER_TEST'] == 'true') return false;
  return Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isLinux ||
      Platform.isMacOS ||
      Platform.isWindows;
}
