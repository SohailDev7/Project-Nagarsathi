import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../constants/validators.dart';
import '../model/field_worker.dart';
import '../repo/admin_officer_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_text_field.dart';

/// Super admin screen that creates and manages field worker accounts.
///
/// A worker account signs in through the staff portal and lands on the worker
/// dashboard. Any ward officer assigns reports to the worker by worker ID.
/// A worker is not tied to a ward.
class FieldWorkerManagementScreen extends StatefulWidget {
  const FieldWorkerManagementScreen({super.key, this.service});

  final AdminOfficerService? service;

  @override
  State<FieldWorkerManagementScreen> createState() =>
      _FieldWorkerManagementScreenState();
}

class _FieldWorkerManagementScreenState
    extends State<FieldWorkerManagementScreen> {
  late final AdminOfficerService _service =
      widget.service ?? AdminOfficerService();
  List<FieldWorker> _workers = const [];
  bool _loading = true;
  String? _error;
  String? _busyUid;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final workers = await _service.getFieldWorkers();
      if (!mounted) return;
      setState(() {
        _workers = workers;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is AdminOfficerException
            ? error.message
            : 'Could not load field workers.';
      });
    }
  }

  Future<void> _addWorker() async {
    final created = await showModalBottomSheet<FieldWorker>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NsColors.of(context).surface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _AddWorkerSheet(service: _service),
    );
    if (created == null || !mounted) return;
    await _load();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Worker invite sent'),
        content: Text(
          'An invite link was sent to ${created.email}.\n\n'
          'The worker opens the link, sets a password, then signs in through '
          'the Staff portal.\n\n'
          'Worker ID: ${created.workerId}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(FieldWorker worker) async {
    if (_busyUid != null) return;
    setState(() => _busyUid = worker.uid);
    try {
      await _service.setFieldWorkerActive(worker.uid, !worker.active);
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is AdminOfficerException
          ? error.message
          : 'Could not update the field worker.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  Future<void> _delete(FieldWorker worker) async {
    if (_busyUid != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete field worker?'),
        content: Text(
          'Delete ${worker.fullName.isEmpty ? worker.email : worker.fullName} '
          '(${worker.workerId})? The worker can no longer sign in. '
          'Assigned reports stay in the feed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete-field-worker'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyUid = worker.uid);
    try {
      await _service.deleteFieldWorker(worker);
      await _load();
    } catch (error) {
      if (!mounted) return;
      final message = error is AdminOfficerException
          ? error.message
          : 'Could not delete the field worker.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _busyUid = null);
    }
  }

  Future<void> _signOut() async {
    await StaffAuthService.signOut();
    await const SessionService().clearStaffSession();
    await const SessionService().saveRememberMe(false);
    await const SessionService().saveAppLock(false);
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Scaffold(
      body: NsBackground(
        staff: true,
        ambientGlow: true,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
                child: Row(
                  children: [
                    NsBackButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Field workers',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            'Worker accounts that sign in through the staff portal',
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
                    IconButton(
                      key: const Key('add-field-worker-btn'),
                      tooltip: 'Add field worker',
                      onPressed: _addWorker,
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                    ),
                    IconButton(
                      tooltip: 'Sign out',
                      onPressed: _signOut,
                      icon: const Icon(Icons.logout_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                        children: [
                          if (_loading)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 40),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (_error != null)
                            _Message(text: _error!)
                          else if (_workers.isEmpty)
                            _Message(
                              text: 'No field workers yet. Add one with the + button.',
                            )
                          else
                            NsIosGroup(
                              children: [
                                for (final worker in _workers)
                                  _WorkerRow(
                                    worker: worker,
                                    busy: _busyUid == worker.uid,
                                    onToggle: () => _toggle(worker),
                                    onDelete: () => _delete(worker),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: tokens.muted,
        ),
      ),
    );
  }
}

class _WorkerRow extends StatelessWidget {
  const _WorkerRow({
    required this.worker,
    required this.busy,
    required this.onToggle,
    required this.onDelete,
  });

  final FieldWorker worker;
  final bool busy;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final name = worker.fullName.isEmpty ? worker.email : worker.fullName;

    return Container(
      key: Key('field-worker-${worker.workerId}'),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    NsChip(
                      label: worker.active ? 'Active' : 'Suspended',
                      tone: worker.active ? NsChipTone.green : NsChipTone.sun,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'ID ${worker.workerId} · ${worker.email}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: tokens.muted,
                  ),
                ),
                Text(
                  busy
                      ? 'Working…'
                      : worker.active
                      ? 'Tap to suspend'
                      : 'Tap to reactivate',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: worker.active,
            onChanged: busy ? null : (_) => onToggle(),
          ),
          IconButton(
            key: Key('delete-field-worker-${worker.workerId}'),
            tooltip: 'Delete field worker',
            onPressed: busy ? null : onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: AppColors.error,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddWorkerSheet extends StatefulWidget {
  const _AddWorkerSheet({required this.service});

  final AdminOfficerService service;

  @override
  State<_AddWorkerSheet> createState() => _AddWorkerSheetState();
}

class _AddWorkerSheetState extends State<_AddWorkerSheet> {
  final _formKey = GlobalKey<FormState>();
  final _workerId = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();

  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _workerId.dispose();
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final worker = await widget.service.createFieldWorker(
        workerId: _workerId.text,
        fullName: _name.text,
        email: _email.text,
        phoneNumber: _phone.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(worker);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error is AdminOfficerException
            ? error.message
            : 'Could not create the field worker. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final insets = MediaQuery.viewInsetsOf(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 20 + insets.bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add field worker',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'The worker gets an invite link by email to set a password, '
                'then signs in through the staff portal. Any ward can assign '
                'this worker.',
                style: TextStyle(fontSize: 13, color: tokens.muted),
              ),
              const SizedBox(height: 16),
              NsTextField(
                key: const Key('worker-id-field'),
                controller: _workerId,
                label: 'Worker ID',
                hint: 'e.g. 102345',
                helper: 'Exactly 6 digits',
                icon: Icons.badge_outlined,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                maxLength: FieldWorker.idLength,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (value) => FieldWorker.idError(value ?? ''),
              ),
              const SizedBox(height: 12),
              NsTextField(
                controller: _name,
                label: 'Full name',
                hint: 'e.g. Ram Bahadur',
                icon: Icons.person_outline_rounded,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                validator: Validators.name,
              ),
              const SizedBox(height: 12),
              NsTextField(
                controller: _email,
                label: 'Email address',
                hint: 'worker@nagarsathi.com',
                icon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'\s')),
                ],
                validator: (value) => Validators.email(value),
              ),
              const SizedBox(height: 12),
              NsTextField(
                controller: _phone,
                label: 'Phone number (optional)',
                hint: '98XXXXXXXX',
                icon: Icons.phone_iphone_rounded,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
                ],
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? null
                    : Validators.nepaliPhone(value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.error,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              NsPrimaryButton(
                key: const Key('create-field-worker-btn'),
                label: 'Create worker account',
                icon: Icons.person_add_alt_1_rounded,
                isLoading: _submitting,
                onPressed: _submitting ? null : _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
