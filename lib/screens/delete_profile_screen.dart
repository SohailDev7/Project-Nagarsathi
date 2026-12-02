import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../features/profile/view_models/delete_profile_view_model.dart';
import '../services/auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_card.dart';
import '../widgets/ns_outline_button.dart';
import '../widgets/ns_primary_button.dart';
import '../widgets/ns_text_field.dart';
import 'login_screen.dart';

class DeleteProfileScreen extends StatelessWidget {
  const DeleteProfileScreen({
    super.key,
    this.authService = const AuthService(),
  });

  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<DeleteProfileViewModel>(
      create: (_) => DeleteProfileViewModel(authService: authService),
      child: const _DeleteProfileView(),
    );
  }
}

class _DeleteProfileView extends StatefulWidget {
  const _DeleteProfileView();

  @override
  State<_DeleteProfileView> createState() => _DeleteProfileViewState();
}

class _DeleteProfileViewState extends State<_DeleteProfileView> {
  final _formKey = GlobalKey<FormState>();

  Future<void> _deleteProfile(DeleteProfileViewModel vm) async {
    if (vm.isLoading || vm.method == null) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;
    await vm.deleteProfile();
  }

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  String _formatDate(DateTime value) {
    final local = value.toLocal();
    return '${local.day} ${_months[local.month - 1]} ${local.year}';
  }

  void _backToSignIn() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final vm = context.watch<DeleteProfileViewModel>();
    final canLeave = !vm.isLoading && vm.result == null;
    return PopScope(
      canPop: canLeave,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Delete my profile'),
          backgroundColor: tokens.background,
          automaticallyImplyLeading: false,
          leading: canLeave
              ? IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                )
              : null,
        ),
        body: NsBackground(
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
              child: vm.result == null
                  ? _buildForm(vm)
                  : _buildResult(vm.result!),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(DeleteProfileViewModel vm) {
    final tokens = NsColors.of(context);
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Delete your profile?',
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.w900,
              color: tokens.heading,
            ),
          ),
          const SizedBox(height: 12),
          NsCard(
            borderColor: tokens.errorBorder,
            child: Text(
              'Your account is deactivated now and permanently deleted after '
              '30 days. Sign in within that time to keep it.\n\n'
              'After deletion your profile, phone number, email and sign-in '
              'credentials are removed, and your public reports and comments '
              'remain without your identity. Deletion cannot be undone.',
              style: TextStyle(color: tokens.ink, height: 1.5),
            ),
          ),
          const SizedBox(height: 22),
          if (vm.method == CitizenDeletionMethod.password)
            NsTextField(
              key: const Key('deletion-password'),
              controller: vm.passwordController,
              label: 'Confirm your password',
              hint: 'Enter your current password',
              icon: Icons.lock_outline_rounded,
              obscureText: true,
              enabled: !vm.isLoading,
              autofillHints: const [AutofillHints.password],
              validator: (value) => (value == null || value.isEmpty)
                  ? 'Enter your password to confirm deletion.'
                  : null,
            ),
          if (vm.method == CitizenDeletionMethod.sms) ...[
            Text(
              'Verify with an SMS code sent to your registered phone: ${vm.phone}',
              style: TextStyle(color: tokens.ink, height: 1.5),
            ),
            const SizedBox(height: 12),
            NsOutlineButton(
              key: const Key('send-deletion-sms'),
              label: vm.resendSeconds > 0
                  ? 'Resend in ${vm.resendSeconds} s'
                  : (vm.smsChallenge == null
                        ? 'Send verification code'
                        : 'Resend code'),
              onPressed: vm.isLoading || vm.resendSeconds > 0
                  ? null
                  : vm.sendSms,
            ),
            if (vm.smsChallenge != null) ...[
              const SizedBox(height: 16),
              if (vm.smsChallenge!.autoCredential != null)
                const Text('Your phone was verified. You can confirm deletion.')
              else
                NsTextField(
                  key: const Key('deletion-sms-code'),
                  controller: vm.codeController,
                  label: 'SMS verification code',
                  hint: '6-digit code',
                  enabled: !vm.isLoading,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 6,
                  validator: (value) => RegExp(r'^\d{6}$').hasMatch(value ?? '')
                      ? null
                      : 'Enter the 6-digit SMS verification code.',
                ),
            ],
          ],
          if (vm.method == CitizenDeletionMethod.google ||
              vm.method == CitizenDeletionMethod.facebook)
            Text(
              vm.method == CitizenDeletionMethod.google
                  ? 'You will verify with the same Google account you used to sign in.'
                  : 'You will verify with the same Facebook account you used to sign in.',
              style: TextStyle(color: tokens.ink, height: 1.5),
            ),
          const SizedBox(height: 16),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              key: const Key('confirm-profile-deletion'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('I understand this is permanent.'),
              value: vm.confirmed,
              onChanged: vm.isLoading
                  ? null
                  : (value) => vm.setConfirmed(value ?? false),
            ),
          ),
          if (vm.error != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                vm.error!,
                key: const Key('profile-deletion-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
          const SizedBox(height: 22),
          NsPrimaryButton(
            key: const Key('confirm-delete-profile'),
            label: 'Delete my profile',
            icon: Icons.person_remove_outlined,
            color: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
            borderColor: tokens.errorBorder,
            shadowColor: tokens.errorBorder,
            isLoading: vm.isLoading,
            onPressed: vm.method == null ? null : () => _deleteProfile(vm),
          ),
          const SizedBox(height: 14),
          NsOutlineButton(
            label: 'Keep my profile',
            onPressed: vm.isLoading
                ? null
                : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(CitizenDeletionResult result) {
    final tokens = NsColors.of(context);
    final deleteAt = result.deleteAt;
    final title = result.completed
        ? 'Profile deleted'
        : (result.scheduled ? 'Account deactivated' : 'Deletion requested');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          result.completed
              ? Icons.check_circle_outline_rounded
              : Icons.hourglass_bottom_rounded,
          size: 58,
          color: result.completed ? tokens.accentText : tokens.errorBorder,
        ),
        const SizedBox(height: 18),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w900,
            color: tokens.heading,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          result.completed
              ? 'Your profile and personal data have been removed. '
                    'Your public contributions no longer identify you. '
                    'You have been signed out.'
              : result.scheduled
              ? 'Your account is deactivated and you have been signed out. '
                    '${deleteAt == null ? 'It will be permanently deleted when the 30-day window ends.' : 'It will be permanently deleted on ${_formatDate(deleteAt)} unless you sign in before then and choose "Keep my account".'}'
              : 'Your request is saved and you have been signed out. '
                    'We will finish removing your personal data within 30 days '
                    'and remove your identity from public contributions.',
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.ink, height: 1.5),
        ),
        if (result.emailStatus != DeletionEmailStatus.unavailable) ...[
          const SizedBox(height: 16),
          Text(
            result.emailStatus == DeletionEmailStatus.sent
                ? 'A confirmation has been sent to your email.'
                : 'Your confirmation email will be sent when cleanup finishes. '
                      'If delivery is interrupted, we will retry it.',
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.muted, height: 1.5),
          ),
        ],
        const SizedBox(height: 28),
        NsPrimaryButton(
          key: const Key('deletion-back-to-sign-in'),
          label: 'Back to sign in',
          onPressed: _backToSignIn,
        ),
      ],
    );
  }
}
