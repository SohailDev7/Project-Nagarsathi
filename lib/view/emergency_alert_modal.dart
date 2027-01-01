import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/emergency_alert.dart';
import '../model/issue_category.dart';
import '../repo/emergency_response_service.dart';
import '../repo/firebase_bootstrap.dart';
import '../repo/location_service.dart';
import '../repo/report_service.dart';

typedef EmergencyReportLoader =
    Future<SubmittedReport?> Function(String reportId);
typedef EmergencyNavigationLauncher = Future<bool> Function(Uri uri);
typedef EmergencyLocationProvider =
    Future<({double latitude, double longitude})?> Function();
typedef EmergencyOnMyWaySender =
    Future<EmergencyOnMyWayResult> Function({
      required String reportId,
      double? latitude,
      double? longitude,
    });

/// Full-screen emergency alert modal for ward officers and field workers.
///
/// It shows the exact GPS coordinates, severity, report details, hazard photos
/// and a Navigate button that opens Google Maps directions.
class EmergencyAlertModal extends StatefulWidget {
  const EmergencyAlertModal({
    super.key,
    required this.alert,
    this.reportLoader,
    this.navigationLauncher,
    this.locationProvider,
    this.onMyWaySender,
  });

  final EmergencyAlertPayload alert;
  final EmergencyReportLoader? reportLoader;
  final EmergencyNavigationLauncher? navigationLauncher;

  /// Current GPS fix for the ETA estimate (injectable for tests).
  final EmergencyLocationProvider? locationProvider;

  /// Sends the "On My Way" action (injectable for tests).
  final EmergencyOnMyWaySender? onMyWaySender;

  @override
  State<EmergencyAlertModal> createState() => _EmergencyAlertModalState();
}

class _EmergencyAlertModalState extends State<EmergencyAlertModal> {
  SubmittedReport? _report;
  bool _loadingReport = true;
  bool _reportFailed = false;
  bool _onMyWayBusy = false;
  bool _onMyWayDone = false;
  String? _onMyWayMessage;

  @override
  void initState() {
    super.initState();
    unawaited(_loadReport());
  }

  Future<void> _loadReport() async {
    try {
      final loader = widget.reportLoader;
      final SubmittedReport? report;
      if (loader != null) {
        report = await loader(widget.alert.reportId);
      } else if (FirebaseBootstrap.isReady) {
        report = await ReportService.instance.fetchReport(
          widget.alert.reportId,
        );
      } else {
        report = null;
      }
      if (!mounted) return;
      setState(() {
        _report = report;
        _loadingReport = false;
        _reportFailed = report == null && loader == null;
      });
      // A rejected or otherwise terminal report must not keep its emergency
      // modal on screen. Dismiss it as soon as the report is known.
      if (report != null && report.isTerminal) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.of(context).maybePop();
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingReport = false;
        _reportFailed = true;
      });
    }
  }

  double? get _latitude =>
      double.tryParse(widget.alert.latitude ?? '') ?? _report?.latitude;

  double? get _longitude =>
      double.tryParse(widget.alert.longitude ?? '') ?? _report?.longitude;

  String get _coordinatesText {
    final exact = widget.alert.coordinatesLabel;
    if (exact.isNotEmpty) return exact;
    final report = _report;
    if (report != null && report.hasLocation) return report.coordinates;
    return 'Location not provided';
  }

  bool get _hasNavigationTarget {
    final lat = _latitude;
    final lng = _longitude;
    return lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }

  Uri? get _navigationUri {
    final lat = _latitude;
    final lng = _longitude;
    if (lat == null || lng == null) return null;
    return widget.alert.navigationUri(
      fallbackLatitude: lat,
      fallbackLongitude: lng,
    );
  }

  Future<void> _openGoogleMaps() async {
    final uri = _navigationUri;
    if (uri == null) {
      _showMessage('No GPS location is available for navigation.');
      return;
    }
    try {
      final launcher = widget.navigationLauncher;
      final opened = launcher != null
          ? await launcher(uri)
          : await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        _showMessage('Could not open Google Maps on this device.');
      }
    } catch (_) {
      if (mounted) _showMessage('Could not open Google Maps on this device.');
    }
  }

  Future<void> _markOnMyWay() async {
    if (_onMyWayBusy || _onMyWayDone) return;
    setState(() {
      _onMyWayBusy = true;
      _onMyWayMessage = null;
    });

    double? latitude;
    double? longitude;
    try {
      final provider =
          widget.locationProvider ?? const LocationService().currentFix;
      final fix = await provider();
      if (fix != null) {
        latitude = fix.latitude;
        longitude = fix.longitude;
      }
    } catch (_) {
      // Denied permission or no fix: still send the response without an ETA.
    }

    EmergencyOnMyWayResult result;
    try {
      final sender =
          widget.onMyWaySender ??
          ({
            required String reportId,
            double? latitude,
            double? longitude,
          }) => const EmergencyResponseService().markOnMyWay(
            reportId: reportId,
            latitude: latitude,
            longitude: longitude,
          );
      result = await sender(
        reportId: widget.alert.reportId,
        latitude: latitude,
        longitude: longitude,
      );
    } catch (_) {
      result = const EmergencyOnMyWayResult(
        ok: false,
        error:
            'Could not reach NagarSathi. Check your connection and try again.',
      );
    }

    if (!mounted) return;
    setState(() {
      _onMyWayBusy = false;
      if (result.ok) {
        _onMyWayDone = true;
        _onMyWayMessage = result.confirmationMessage;
      } else {
        _onMyWayMessage = result.errorMessage;
      }
    });
    _showMessage(_onMyWayMessage!);
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  String get _categoryLabel {
    final report = _report;
    if (report != null) return report.category.labelFor(language: 'en');
    final key = widget.alert.category.trim();
    if (key.isEmpty) return 'Emergency hazard';
    return IssueCategory.fromStoredKey(key).labelFor(language: 'en');
  }

  String get _severityLabel {
    final severity = widget.alert.severity.trim();
    return severity.isEmpty ? 'CRITICAL' : severity.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final alert = widget.alert;
    final report = _report;
    final description = (report?.description ?? '').trim().isNotEmpty
        ? report!.description.trim()
        : alert.body;
    final photos = report?.photoUrls ?? const <String>[];
    final trackingCode = (report?.trackingCode ?? alert.trackingCode ?? '')
        .trim();
    final ward = report?.ward;

    return Scaffold(
      key: const Key('emergency-alert-modal'),
      backgroundColor: tokens.background,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              key: const Key('emergency-alert-header'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
              color: const Color(0xFFB91C1C),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'EMERGENCY ALERT',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          alert.title,
                          key: const Key('emergency-alert-title'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            height: 1.2,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        if (trackingCode.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            trackingCode,
                            key: const Key('emergency-alert-tracking'),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    key: const Key('emergency-alert-close'),
                    tooltip: 'Close alert',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Container(
                          key: const Key('emergency-alert-severity'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFFDC2626,
                            ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0xFFDC2626)),
                          ),
                          child: Text(
                            'SEVERITY: $_severityLabel',
                            style: const TextStyle(
                              color: Color(0xFFB91C1C),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceSoft,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _categoryLabel,
                            key: const Key('emergency-alert-category'),
                            style: TextStyle(
                              color: tokens.ink,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (ward != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceSoft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Ward $ward',
                              style: TextStyle(
                                color: tokens.ink,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _SectionCard(
                      title: 'Exact GPS coordinates',
                      icon: Icons.my_location_rounded,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SelectableText(
                            _coordinatesText,
                            key: const Key('emergency-alert-coordinates'),
                            style: TextStyle(
                              color: tokens.heading,
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              key: const Key('emergency-alert-navigate'),
                              onPressed: _hasNavigationTarget
                                  ? _openGoogleMaps
                                  : null,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF1A73E8),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(
                                Icons.navigation_rounded,
                                size: 19,
                              ),
                              label: const Text('Navigate with Google Maps'),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 48,
                            child: FilledButton.icon(
                              key: const Key('emergency-alert-on-my-way'),
                              onPressed: _onMyWayBusy || _onMyWayDone
                                  ? null
                                  : _markOnMyWay,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFB91C1C),
                                foregroundColor: Colors.white,
                              ),
                              icon: _onMyWayBusy
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.directions_run_rounded,
                                      size: 19,
                                    ),
                              label: Text(
                                _onMyWayDone
                                    ? 'On My Way sent'
                                    : 'On My Way',
                              ),
                            ),
                          ),
                          if (_onMyWayMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _onMyWayMessage!,
                              key: const Key('emergency-alert-on-my-way-status'),
                              style: TextStyle(
                                color: tokens.muted,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _SectionCard(
                      title: 'Report details',
                      icon: Icons.description_outlined,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            description,
                            key: const Key('emergency-alert-description'),
                            style: TextStyle(
                              color: tokens.ink,
                              fontSize: 14,
                              height: 1.35,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (report != null && report.locationLabel != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              report.locationLabel!,
                              style: TextStyle(
                                color: tokens.muted,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          if (trackingCode.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Report: $trackingCode',
                              style: TextStyle(
                                color: tokens.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _SectionCard(
                      title: 'Hazard photos',
                      icon: Icons.photo_camera_back_outlined,
                      child: _buildPhotos(tokens, photos),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 46,
                      child: OutlinedButton(
                        key: const Key('emergency-alert-dismiss'),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Dismiss alert'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotos(NsColors tokens, List<String> photos) {
    if (_loadingReport) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (photos.isEmpty) {
      return Text(
        _reportFailed
            ? 'Hazard photos could not be loaded.'
            : 'No hazard photos were attached to this report.',
        key: const Key('emergency-alert-no-photos'),
        style: TextStyle(
          color: tokens.muted,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    return SizedBox(
      key: const Key('emergency-alert-photos'),
      height: 128,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) => ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.network(
            photos[index],
            key: Key('emergency-photo-$index'),
            width: 128,
            height: 128,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              width: 128,
              height: 128,
              color: tokens.surfaceSoft,
              child: Icon(
                Icons.broken_image_outlined,
                color: tokens.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: tokens.muted),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  color: tokens.muted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
