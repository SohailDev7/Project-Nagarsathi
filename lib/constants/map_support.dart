import 'map_support_io.dart'
    if (dart.library.js_interop) 'map_support_web.dart'
    as platform;

/// Whether a live MapLibre map can be created in this process.
///
/// MapLibre needs a registered platform implementation. Widget tests run
/// without one, so the screens fall back to a static surface instead of
/// throwing "MapLibre is not supported on this platform".
bool get mapRenderingSupported => platform.mapRenderingSupported;
