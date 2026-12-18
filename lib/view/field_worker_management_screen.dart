import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_theme.dart';
import '../constants/validators.dart';
import '../model/field_worker.dart';
import '../model/municipality.dart';
import '../repo/admin_officer_service.dart';
import '../repo/auth_service.dart';
import '../repo/session_service.dart';
import '../repo/staff_auth_service.dart';
import '../repo/worker_verification_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_chip.dart';
import '../widgets/ns_otp_input.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_text_field.dart';

/// Super admin screen that creates and manages field worker accounts.
///
/// A worker account signs in through the staff portal and lands on the worker
/// dashboard. Ward officers assign reports to the worker by worker ID.
class FieldWorkerManagementScreen extends StatefulWidget {
  const FieldWorkerManagementScreen({
    super.key,
    this.service,
  });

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
        title: const Text('Field worker created'),
        content: Text(
          'Give these sign-in details to the worker.\n\n'
          'Worker ID: ${created.workerId}\n'
          'Email: ${created.email}\n'
          'Temporary password: ${created.tempPassword ?? 'sent by email'}',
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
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
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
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
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: tokens.heading,
                            ),
                          ),
                          Text(
                            'Worker accounts that sign in through the staff portal',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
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
                        Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        )
                      else if (_workers.isEmpty)
                        Text(
                          'No field workers yet. Add one with the + button.',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tokens.muted,
                          ),
                        )
                      else
                        for (final worker in _workers)
                          _WorkerCard(
                            worker: worker,
                            busy: _busyUid == worker.uid,
                            onToggle: () => _toggle(worker),
                          ),
                    ],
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

class _WorkerCard extends StatelessWidget {
  const _WorkerCard({
    required this.worker,
    required this.busy,
    required this.onToggle,
  });

  final FieldWorker worker;
  final bool busy;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final municipality = Municipality.fromValue(worker.municipality);
    final ward = worker.assignedWard;

    return Container(
      key: Key('field-worker-${worker.workerId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  worker.fullName.isEmpty ? worker.email : worker.fullName,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: tokens.heading,
                  ),
                ),
              ),
              NsChip(
                label: worker.active ? 'Active' : 'Suspended',
                tone: worker.active ? NsChipTone.green : NsChipTone.sun,
                compact: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              NsChip(
                label: 'Worker ID: ${worker.workerId}',
                tone: NsChipTone.sky,
                compact: true,
              ),
              if (ward != null)
                NsChip(
                  label: municipality.wardLabel(ward),
                  tone: NsChipTone.muted,
                  compact: true,
                ),
              if (worker.emailVerified)
                const NsChip(
                  label: 'Email verified',
                  tone: NsChipTone.green,
                  compact: true,
                ),
              if (worker.phoneVerified)
                const NsChip(
                  label: 'Phone verified',
                  tone: NsChipTone.green,
                  compact: true,
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            worker.email,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.muted,
            ),
          ),
          if (worker.phoneNumber.trim().isNotEmpty)
            Text(
              worker.phoneNumber,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy ? null : onToggle,
              child: Text(
                busy
                    ? 'Working…'
                    : worker.active
                    ? 'Suspend'
                    : 'Reactivate',
              ),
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
  final _emailCode = TextEditingController();
  final _phoneCode = TextEditingController();

  late final WorkerVerificationService _verification =
      WorkerVerificationService();

  Municipality _municipality = Municipality.kmc;
  int _ward = 1;
  bool _submitting = false;
  String? _error;

  // Email verification state.
  bool _emailCodeSent = false;
  bool _emailVerified = false;
  bool _emailSending = false;
  bool _emailVerifying = false;
  String? _emailError;

  // Phone verification state.
  bool _phoneCodeSent = false;
  bool _phoneVerified = false;
  bool _phoneSending = false;
  bool _phoneVerifying = false;
  String? _phoneError;
  WorkerSmsChallenge? _smsChallenge;

  // Phone verification is optional for now; email verification is required.
  bool get _canCreate => !_submitting && _emailVerified;

  @override
  void dispose() {
    unawaited(_verification.dispose());
    _workerId.dispose();
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _emailCode.dispose();
    _phoneCode.dispose();
    super.dispose();
  }

  void _onEmailChanged(String _) {
    if (!_emailCodeSent && !_emailVerified && _emailError == null) return;
    setState(() {
      _emailCodeSent = false;
      _emailVerified = false;
      _emailError = null;
      _emailCode.clear();
    });
  }

  void _onPhoneChanged(String _) {
    if (!_phoneCodeSent && !_phoneVerified && _phoneError == null) return;
    setState(() {
      _phoneCodeSent = false;
      _phoneVerified = false;
      _phoneError = null;
      _smsChallenge = null;
      _phoneCode.clear();
    });
  }

  Future<void> _sendEmailCode() async {
    if (_emailSending || _emailVerifying) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final emailError = Validators.email(email);
    if (emailError != null) {
      setState(() => _emailError = emailError);
      return;
    }
    setState(() {
      _emailSending = true;
      _emailError = null;
    });
    try {
      await _verification.sendEmailCode(email);
      if (!mounted) return;
      setState(() {
        _emailSending = false;
        _emailCodeSent = true;
        _emailCode.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _emailSending = false;
        _emailError = error is AuthFailure
            ? error.message
            : 'Could not send the email code. Please try again.';
      });
    }
  }

  Future<void> _verifyEmailCode() async {
    if (_emailVerifying || _emailVerified) return;
    FocusScope.of(context).unfocus();
    final email = _email.text.trim();
    final code = _emailCode.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(
        () => _emailError = 'Enter the 6-digit code sent to the worker email.',
      );
      return;
    }
    setState(() {
      _emailVerifying = true;
      _emailError = null;
    });
    try {
      await _verification.verifyEmailCode(email: email, code: code);
      if (!mounted) return;
      setState(() {
        _emailVerifying = false;
        _emailVerified = true;
        _emailCodeSent = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _emailVerifying = false;
        _emailError = error is AuthFailure
            ? error.message
            : 'Could not verify the email. Please try again.';
      });
    }
  }

  Future<void> _sendPhoneCode({bool resending = false}) async {
    if (_phoneSending || _phoneVerifying) return;
    FocusScope.of(context).unfocus();
    final phoneError = Validators.nepaliPhone(_phone.text);
    if (phoneError != null) {
      setState(
        () => _phoneError =
            'Enter a valid Nepali mobile number. Example: 98XXXXXXXX',
      );
      return;
    }
    setState(() {
      _phoneSending = true;
      _phoneError = null;
    });
    try {
      final challenge = await _verification.sendPhoneCode(
        _phone.text,
        previous: resending ? _smsChallenge : null,
      );
      if (!mounted) return;
      setState(() {
        _phoneSending = false;
        _smsChallenge = challenge;
        _phoneCodeSent = true;
        _phoneCode.clear();
      });
      if (challenge.autoCredential != null) {
        await _verifyPhoneCode(autoVerified: true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phoneSending = false;
        _phoneError = error is AuthFailure
            ? error.message
            : 'Could not send the SMS code. Please try again.';
      });
    }
  }

  Future<void> _verifyPhoneCode({bool autoVerified = false}) async {
    if (_phoneVerifying || _phoneVerified) return;
    final challenge = _smsChallenge;
    if (challenge == null) {
      setState(() => _phoneError = 'Send an SMS code first.');
      return;
    }
    FocusScope.of(context).unfocus();
    final code = _phoneCode.text.trim();
    if (!autoVerified && !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _phoneError = 'Enter the 6-digit SMS code.');
      return;
    }
    setState(() {
      _phoneVerifying = true;
      _phoneError = null;
    });
    try {
      await _verification.verifyPhoneCode(challenge: challenge, code: code);
      if (!mounted) return;
      setState(() {
        _phoneVerifying = false;
        _phoneVerified = true;
        _phoneCodeSent = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _phoneVerifying = false;
        _phoneError = error is AuthFailure
            ? error.message
            : 'Could not verify the phone. Please try again.';
      });
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_emailVerified) {
      setState(() {
        _error = 'Verify the worker email before creating the account.';
      });
      return;
    }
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
        assignedWard: _ward,
        municipality: _municipality,
        emailVerified: _emailVerified,
        phoneVerified: _phoneVerified,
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

  Widget _buildEmailVerification(NsColors tokens) {
    if (_emailVerified) {
      return Row(
        key: const Key('worker-email-verified'),
        children: [
          Icon(Icons.verified_rounded, size: 17, color: tokens.accentText),
          const SizedBox(width: 6),
          Text(
            'Email verified',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _emailCodeSent
                    ? 'Enter the 6-digit code sent to ${_email.text.trim()}.'
                    : 'Verify the worker email with a 6-digit code.',
                style: TextStyle(fontSize: 12, color: tokens.muted),
              ),
            ),
            TextButton(
              key: const Key('worker-email-send-code'),
              onPressed: _emailSending ? null : _sendEmailCode,
              child: Text(
                _emailSending
                    ? 'Sending…'
                    : _emailCodeSent
                    ? 'Resend code'
                    : 'Send code',
              ),
            ),
          ],
        ),
        if (_emailCodeSent) ...[
          NsOtpInput(
            key: const Key('worker-email-otp'),
            controller: _emailCode,
            enabled: !_emailVerifying,
            hasError: _emailError != null,
            autofocus: false,
            onChanged: (_) => setState(() => _emailError = null),
            onCompleted: (_) => _verifyEmailCode(),
          ),
          const SizedBox(height: 8),
          NsPrimaryButton(
            key: const Key('worker-email-verify'),
            label: 'Verify email',
            height: 44,
            isLoading: _emailVerifying,
            onPressed: _emailVerifying ? null : _verifyEmailCode,
          ),
        ],
        if (_emailError != null) ...[
          const SizedBox(height: 6),
          Text(
            _emailError!,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.error,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPhoneVerification(NsColors tokens) {
    if (_phoneVerified) {
      return Row(
        key: const Key('worker-phone-verified'),
        children: [
          Icon(Icons.verified_rounded, size: 17, color: tokens.accentText),
          const SizedBox(width: 6),
          Text(
            'Phone verified',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.heading,
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _phoneCodeSent
                    ? 'Enter the 6-digit SMS code sent to ${_phone.text.trim()}.'
                    : 'Optional: verify the worker phone with an SMS code.',
                style: TextStyle(fontSize: 12, color: tokens.muted),
              ),
            ),
            TextButton(
              key: const Key('worker-phone-send-code'),
              onPressed: _phoneSending
                  ? null
                  : () => _sendPhoneCode(resending: _phoneCodeSent),
              child: Text(
                _phoneSending
                    ? 'Sending…'
                    : _phoneCodeSent
                    ? 'Resend code'
                    : 'Send code',
              ),
            ),
          ],
        ),
        if (_phoneCodeSent) ...[
          NsOtpInput(
            key: const Key('worker-phone-otp'),
            controller: _phoneCode,
            enabled: !_phoneVerifying,
            hasError: _phoneError != null,
            autofocus: false,
            onChanged: (_) => setState(() => _phoneError = null),
            onCompleted: (_) => _verifyPhoneCode(),
          ),
          const SizedBox(height: 8),
          NsPrimaryButton(
            key: const Key('worker-phone-verify'),
            label: 'Verify phone',
            height: 44,
            isLoading: _phoneVerifying,
            onPressed: _phoneVerifying ? null : () => _verifyPhoneCode(),
          ),
        ],
        if (_phoneError != null) ...[
          const SizedBox(height: 6),
          Text(
            _phoneError!,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.error,
            ),
          ),
        ],
      ],
    );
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
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'The worker signs in through the staff portal with this email '
                'and a temporary password.',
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
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                ],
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
                onChanged: _onEmailChanged,
                validator: (value) => Validators.email(value),
              ),
              const SizedBox(height: 8),
              _buildEmailVerification(tokens),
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
                onChanged: _onPhoneChanged,
                validator: (value) => (value == null || value.trim().isEmpty)
                    ? null
                    : Validators.nepaliPhone(value),
              ),
              const SizedBox(height: 8),
              _buildPhoneVerification(tokens),
              const SizedBox(height: 14),
              Text(
                'MUNICIPALITY',
                style: TextStyle(
                  fontSize: 10.5,
                  letterSpacing: 0.7,
                  fontWeight: FontWeight.w700,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final municipality in Municipality.values)
                    ChoiceChip(
                      label: Text(municipality.code),
                      selected: _municipality == municipality,
                      onSelected: (_) => setState(() {
                        _municipality = municipality;
                        if (!municipality.hasWard(_ward)) {
                          _ward = municipality.wardCount;
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                key: const Key('worker-ward-field'),
                initialValue: _ward,
                decoration: const InputDecoration(
                  labelText: 'Assigned ward',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (var ward = 1; ward <= _municipality.wardCount; ward++)
                    DropdownMenuItem(
                      value: ward,
                      child: Text('Ward $ward'),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _ward = value);
                },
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
              if (!_emailVerified) ...[
                const SizedBox(height: 10),
                Text(
                  'Verify the worker email to enable account creation.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              NsPrimaryButton(
                key: const Key('create-field-worker-btn'),
                label: 'Create worker account',
                icon: Icons.person_add_alt_1_rounded,
                isLoading: _submitting,
                onPressed: _canCreate ? _submit : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
