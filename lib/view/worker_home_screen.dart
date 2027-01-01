import 'dart:async';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../constants/image_compress.dart';
import '../model/civic_report.dart';
import '../model/field_worker.dart';
import '../model/report_progress.dart';
import '../model/emergency_alert.dart';
import '../repo/emergency_alert_coordinator.dart';
import '../repo/emergency_alert_service.dart';
import '../repo/emergency_dispatch_sender.dart';
import '../repo/field_worker_service.dart';
import '../repo/push_token_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_route.dart';
import 'staff_login_screen.dart';

/// Home for a signed-in field worker: the reports assigned to this worker ID.
///
/// The worker starts each assigned job, then closes it with proof photos.
/// No ward approval step.
class WorkerHomeScreen extends StatefulWidget {
  const WorkerHomeScreen({
    super.key,
    required this.staffIdentifier,
    this.isPhone = false,
    this.showRememberMePrompt = false,
    this.service = const FieldWorkerService(),
  });

  final String staffIdentifier;
  final bool isPhone;
  final bool showRememberMePrompt;
  final FieldWorkerService service;

  @override
  State<WorkerHomeScreen> createState() => _WorkerHomeScreenState();
}

class _WorkerHomeScreenState extends State<WorkerHomeScreen> {
  FieldWorker? _worker;
  bool _loading = true;
  String? _error;
  String? _busyReportId;

  @override
  void initState() {
    super.initState();
    // US-38: this field worker workspace receives emergency responder alerts.
    // Mark ready and prepare the responder channel in the same post-frame
    // callback, after the navigator exists. Preparing after readiness lets a
    // cold-start tap open the modal instead of being queued and cancelled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      EmergencyAlertCoordinator.instance.markResponderReady();
      unawaited(EmergencyAlertService.instance.prepareForResponder());
    });
    _loadWorker();
    if (widget.showRememberMePrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybePromptRememberMe();
      });
    }
  }

  @override
  void dispose() {
    EmergencyAlertCoordinator.instance.markResponderNotReady();
    super.dispose();
  }

  Future<void> _maybePromptRememberMe() async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    await showRememberMeNotification(
      context: context,
      isStaff: true,
      staffIdentifier: widget.staffIdentifier,
      isPhone: widget.isPhone,
      isWorker: true,
    );
  }

  Future<void> _loadWorker() async {
    try {
      final worker = await widget.service.loadCurrentWorker();
      if (!mounted) return;
      setState(() {
        _worker = worker;
        _loading = false;
        _error = worker == null
            ? 'No field worker account is linked to this sign-in.'
            : null;
      });
      if (worker != null && worker.active) {
        unawaited(PushTokenService.instance.startForSignedInResponder());
        // Re-assert responder readiness and flush any alert that arrived while
        // the worker account was still loading.
        EmergencyAlertCoordinator.instance.markResponderReady();
        unawaited(EmergencyAlertService.instance.prepareForResponder());
        // Recover any emergency dispatch that was skipped because this device
        // was not registered when the report was assigned.
        unawaited(_recoverPendingEmergencyAlerts(worker));
      } else {
        EmergencyAlertCoordinator.instance.markResponderNotReady();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load your worker account.';
      });
      EmergencyAlertCoordinator.instance.markResponderNotReady();
    }
  }

  Future<void> _recoverPendingEmergencyAlerts(FieldWorker worker) async {
    try {
      final reports =
          await widget.service.watchWorkerReports(worker.workerId).first;
      for (final report in reports) {
        if (!report.isEmergency) continue;
        if (report.isTerminal) {
          EmergencyAlertCoordinator.instance.dismissRejectedReport(report.id);
          continue;
        }
        final payload = EmergencyAlertPayload(
          reportId: report.id,
          trackingCode: report.trackingCode,
          category: report.category.key,
          severity: 'critical',
          latitude: report.latitude?.toString(),
          longitude: report.longitude?.toString(),
          title:
              'EMERGENCY HAZARD: ${report.category.labelFor(language: 'en')}',
          body: report.description,
        );
        EmergencyAlertCoordinator.instance.handleAlert(payload);
        unawaited(
          const EmergencyDispatchSender().dispatch(reportId: report.id),
        );
      }
    } catch (_) {
      // Recovery is best effort.
    }
  }

  Future<void> _signOut() async {
    await EmergencyAlertCoordinator.instance.clearPending();
    await StaffAuthService.signOut();
    await const SessionService().clearStaffSession();
    await const SessionService().saveRememberMe(false);
    await const SessionService().saveAppLock(false);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      NsPageRoute<void>(
        style: NsTransitionStyle.fade,
        builder: (_) => const StaffLoginScreen(),
      ),
      (route) => false,
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _startJob(SubmittedReport report) async {
    if (_busyReportId != null) return;
    setState(() => _busyReportId = report.id);
    try {
      await widget.service.startWork(report.id);
      _showMessage('Work started. The job is now In Progress.');
    } catch (_) {
      _showMessage('Could not start the work. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busyReportId = null);
    }
  }

  Future<void> _openResolve(SubmittedReport report) async {
    if (_busyReportId != null) return;
    final worker = _worker;
    if (worker == null) return;
    final result = await showModalBottomSheet<
      ({List<Uint8List> photos, String note})
    >(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _ResolveJobSheet(),
    );
    if (result == null || !mounted) return;
    setState(() => _busyReportId = report.id);
    try {
      await widget.service.submitResolution(
        reportId: report.id,
        workerId: worker.workerId,
        photos: result.photos,
        note: result.note,
      );
      _showMessage('Job marked resolved. The report is closed.');
    } catch (error) {
      final message = error is StateError && error.message.trim().isNotEmpty
          ? error.message.trim()
          : 'Could not send the resolution. Check your connection and try again.';
      _showMessage(message);
    } finally {
      if (mounted) setState(() => _busyReportId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final worker = _worker;

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            onRefresh: _loadWorker,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.engineering_rounded,
                      size: 26,
                      color: tokens.accentText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Worker dashboard',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            widget.staffIdentifier,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('worker-sign-out'),
                      onPressed: _signOut,
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Sign out'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null || worker == null)
                  NsCard(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _error ?? 'No field worker account is linked to this sign-in.',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                  )
                else ...[
                  _WorkerIdentityCard(worker: worker),
                  const SizedBox(height: 16),
                  StreamBuilder<List<SubmittedReport>>(
                    stream: widget.service.watchWorkerReports(worker.workerId),
                    builder: (context, snapshot) {
                      final emergency = (snapshot.data ?? const <SubmittedReport>[]) 
                          .where(
                            (report) =>
                                report.isEmergency &&
                                !report.isTerminal,
                          )
                          .toList();
                      if (emergency.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: NsCard(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'PENDING EMERGENCY ALERTS',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final report in emergency) ...[
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: FilledButton.icon(
                                    onPressed: () {
                                      EmergencyAlertCoordinator.instance
                                          .handleAlert(
                                            EmergencyAlertPayload(
                                              reportId: report.id,
                                              trackingCode: report.trackingCode,
                                              category: report.category.key,
                                              severity: 'critical',
                                              latitude: report.latitude
                                                  ?.toString(),
                                              longitude: report.longitude
                                                  ?.toString(),
                                              title:
                                                  'EMERGENCY HAZARD: ${report.category.labelFor(language: 'en')}',
                                              body: report.description,
                                            ),
                                          );
                                    },
                                    icon: const Icon(
                                      Icons.warning_amber_rounded,
                                    ),
                                    label: Text(
                                      '${report.category.labelFor(language: 'en')} '
                                      '· ${report.trackingCode}',
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  NsCard(
                    padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'ASSIGNED JOBS',
                          style: TextStyle(
                            fontSize: 10.5,
                            letterSpacing: 0.7,
                            fontWeight: FontWeight.w700,
                            color: tokens.muted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        StreamBuilder<List<SubmittedReport>>(
                          stream: widget.service.watchWorkerReports(
                            worker.workerId,
                          ),
                          builder: (context, snapshot) {
                            if (snapshot.hasError) {
                              return Text(
                                'Could not load your assigned jobs.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.muted,
                                ),
                              );
                            }
                            if (!snapshot.hasData) {
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Center(
                                  child: SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                ),
                              );
                            }
                            final reports = snapshot.data!;
                            if (reports.isEmpty) {
                              return Text(
                                'No reports are assigned to ${worker.workerId} yet.',
                                key: const Key('worker-no-jobs'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.muted,
                                ),
                              );
                            }
                            return Column(
                              children: [
                                for (final report in reports)
                                  _WorkerJobTile(
                                    report: report,
                                    busy: _busyReportId == report.id,
                                    onStart: () => _startJob(report),
                                    onResolve: () => _openResolve(report),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkerIdentityCard extends StatelessWidget {
  const _WorkerIdentityCard({required this.worker});

  final FieldWorker worker;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return NsCard(
      key: const Key('worker-identity-card'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            worker.fullName,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              NsChip(
                key: const Key('worker-id-chip'),
                label: 'Worker ID: ${worker.workerId}',
                tone: NsChipTone.sky,
                compact: true,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WorkerJobTile extends StatelessWidget {
  const _WorkerJobTile({
    required this.report,
    required this.busy,
    required this.onStart,
    required this.onResolve,
  });

  final SubmittedReport report;
  final bool busy;
  final VoidCallback onStart;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final team = MaintenanceTeam.tryFromKey(report.assignedTeam)?.label ?? '';
    final status = _statusLabel(report.status);
    final notes = report.progressNotes;

    return Container(
      key: Key('worker-job-${report.id}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.category.labelFor(language: 'en'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                    color: tokens.heading,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              NsChip(label: status, compact: true),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            report.trackingCode,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: tokens.muted,
            ),
          ),
          if (report.description.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              report.description.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ],
          if (team.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              team,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ],
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Latest update: ${notes.first.body}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tokens.accentText,
              ),
            ),
          ],
          if (report.status == SubmittedReport.statusAssigned) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: Key('worker-start-${report.id}'),
                onPressed: busy ? null : onStart,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_circle_fill_rounded, size: 18),
                label: const Text('Start work'),
              ),
            ),
          ] else if (report.status == SubmittedReport.statusInProgress) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: Key('worker-resolve-${report.id}'),
                onPressed: busy ? null : onResolve,
                icon: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.task_alt_rounded, size: 18),
                label: const Text('Mark resolved with photos'),
              ),
            ),
          ] else if (report.status == SubmittedReport.statusResolved) ...[
            const SizedBox(height: 8),
            Text(
              'This job is resolved and closed.',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _statusLabel(String status) => switch (status) {
    SubmittedReport.statusAssigned => 'Assigned',
    SubmittedReport.statusInProgress => 'In progress',
    SubmittedReport.statusResolvedPending => 'Awaiting approval',
    SubmittedReport.statusResolved => 'Resolved',
    SubmittedReport.statusRejected => 'Rejected',
    _ => 'Reported',
  };
}

/// Collects proof photos (compulsory) and an optional note before the worker
/// marks the job resolved.
class _ResolveJobSheet extends StatefulWidget {
  const _ResolveJobSheet();

  @override
  State<_ResolveJobSheet> createState() => _ResolveJobSheetState();
}

class _ResolveJobSheetState extends State<_ResolveJobSheet> {
  final _note = TextEditingController();
  final List<Uint8List> _photos = [];
  bool _picking = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    final remaining = FieldWorkerService.maxResolutionPhotos - _photos.length;
    if (remaining <= 0 || _picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final picker = ImagePicker();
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
      for (final file in picked.take(remaining)) {
        final raw = await file.readAsBytes();
        if (raw.isEmpty) continue;
        _photos.add(compressReportImage(raw));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not read the photo.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final canSubmit = _photos.isNotEmpty && !_picking;

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 20 + insets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Mark job resolved',
              style: TextStyle(
                fontSize: 22,
                height: 1.2,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Add at least one photo of the finished work. '
              'The report closes right away.',
              style: TextStyle(fontSize: 13, height: 1.35, color: tokens.muted),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('worker-resolve-add-gallery'),
                    onPressed: _picking
                        ? null
                        : () => _pick(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library_rounded, size: 18),
                    label: const Text('Gallery'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const Key('worker-resolve-add-camera'),
                    onPressed: _picking
                        ? null
                        : () => _pick(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded, size: 18),
                    label: const Text('Camera'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Photos: ${_photos.length}/${FieldWorkerService.maxResolutionPhotos}'
              ' · tap a photo to remove it',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 8),
              SizedBox(
                height: 90,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, index) => GestureDetector(
                    key: Key('worker-resolve-photo-$index'),
                    onTap: () => setState(() => _photos.removeAt(index)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _photos[index],
                        width: 90,
                        height: 90,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('worker-resolve-note'),
              controller: _note,
              maxLength: 280,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note for the ward officer (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('worker-resolve-confirm'),
              onPressed: canSubmit
                  ? () => Navigator.of(context).pop((
                      photos: List<Uint8List>.unmodifiable(_photos),
                      note: _note.text.trim(),
                    ))
                  : null,
              child: const Text('Mark resolved'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
