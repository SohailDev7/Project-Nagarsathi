import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../model/civic_report.dart';
import '../model/field_worker.dart';
import '../model/report_progress.dart';
import '../repo/field_worker_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_remember_me_notification.dart';
import '../widgets/ns_route.dart';
import 'staff_login_screen.dart';

/// Home for a signed-in field worker: the reports assigned to this worker ID.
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

  @override
  void initState() {
    super.initState();
    _loadWorker();
    if (widget.showRememberMePrompt) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybePromptRememberMe();
      });
    }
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load your worker account.';
      });
    }
  }

  Future<void> _signOut() async {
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
                                  _WorkerJobTile(report: report),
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
              if (worker.assignedWard != null)
                NsChip(
                  label: 'Ward ${worker.assignedWard}',
                  tone: NsChipTone.green,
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
  const _WorkerJobTile({required this.report});

  final SubmittedReport report;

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
        ],
      ),
    );
  }

  static String _statusLabel(String status) => switch (status) {
    SubmittedReport.statusAssigned => 'Assigned',
    SubmittedReport.statusInProgress => 'In progress',
    SubmittedReport.statusResolved => 'Resolved',
    SubmittedReport.statusRejected => 'Rejected',
    _ => 'Reported',
  };
}
