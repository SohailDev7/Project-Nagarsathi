import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_strings.dart';
import '../repo/auth_service.dart';
import '../constants/app_theme.dart';
import '../constants/validators.dart';
import 'ns_primary_button.dart';
import 'ns_text_field.dart';
import '../viewmodel/profile_setup_view_model.dart';

export '../viewmodel/profile_setup_view_model.dart' show ProfileSetupResult;

/// Collects the name, unique username and optional phone that the shortened
/// sign-up no longer asks for, plus the "Remember me" choice so first-time
/// citizens see one popup instead of two.
///
/// Returns the saved profile and preference, or `null` when nothing was saved.
/// The dialog cannot be dismissed with the back button or a tap outside it,
/// since the details are required.
Future<ProfileSetupResult?> showProfileSetupDialog({
  required BuildContext context,
  required Map<String, dynamic>? profile,
  AuthService authService = const AuthService(),
  VoidCallback? onSignOut,
  bool rememberMeDefault = true,
}) {
  return showDialog<ProfileSetupResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: _ProfileSetupDialog(
        profile: profile,
        authService: authService,
        onSignOut: onSignOut,
        rememberMeDefault: rememberMeDefault,
      ),
    ),
  );
}

class _ProfileSetupDialog extends StatelessWidget {
  const _ProfileSetupDialog({
    required this.profile,
    required this.authService,
    required this.rememberMeDefault,
    this.onSignOut,
  });

  final Map<String, dynamic>? profile;
  final AuthService authService;
  final bool rememberMeDefault;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<ProfileSetupViewModel>(
      create: (_) => ProfileSetupViewModel(
        profile: profile,
        authService: authService,
        rememberMeDefault: rememberMeDefault,
      ),
      child: _ProfileSetupDialogView(onSignOut: onSignOut),
    );
  }
}

class _ProfileSetupDialogView extends StatelessWidget {
  const _ProfileSetupDialogView({this.onSignOut});

  final VoidCallback? onSignOut;

  Future<void> _save(
    BuildContext context,
    ProfileSetupViewModel viewModel,
  ) async {
    FocusScope.of(context).unfocus();
    final result = await viewModel.save(context.l10n);
    if (result == null || !context.mounted) return;
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<ProfileSetupViewModel>();
    final tokens = NsColors.of(context);
    final strings = context.l10n;

    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NsTokens.cardRadius),
        side: BorderSide(color: tokens.border, width: NsTokens.borderWidth),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        child: Form(
          key: viewModel.formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.badge_rounded, size: 40, color: tokens.accentText),
              const SizedBox(height: 10),
              Text(
                strings.profileSetupTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 21,
                  height: 1.2,
                  fontWeight: FontWeight.w900,
                  color: tokens.heading,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                strings.profileSetupSubtitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 18),
              NsTextField(
                controller: viewModel.nameController,
                label: strings.fullName,
                hint: 'Sita Sharma',
                icon: Icons.person_rounded,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                validator: (v) => Validators.name(v, strings: strings),
                autofillHints: const [AutofillHints.name],
                autofocus: true,
                onChanged: (_) => viewModel.clearError(),
              ),
              const SizedBox(height: 13),
              NsTextField(
                controller: viewModel.usernameController,
                label: strings.username,
                hint: strings.usernameHint,
                icon: Icons.alternate_email_rounded,
                textInputAction: TextInputAction.next,
                validator: (v) => Validators.username(v, strings: strings),
                autocorrect: false,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9._]')),
                ],
                helper: strings.usernameHelper,
                onChanged: (_) => viewModel.clearError(),
              ),
              const SizedBox(height: 13),
              NsTextField(
                controller: viewModel.phoneController,
                label: '${strings.phone} (${strings.optional})',
                hint: '+977 98XXXXXXXX',
                icon: Icons.phone_iphone_rounded,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                validator: (v) => Validators.optionalPhone(v, strings: strings),
                autofillHints: const [AutofillHints.telephoneNumber],
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
                ],
                helper: strings.signUpPhoneHelper,
                onChanged: (_) => viewModel.clearError(),
                onFieldSubmitted: (_) => _save(context, viewModel),
              ),
              if (viewModel.error != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    viewModel.error!,
                    key: const Key('profile-setup-error'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      fontWeight: FontWeight.w700,
                      color: tokens.errorBorder,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: viewModel.toggleRememberMe,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Checkbox(
                        key: const Key('profile-setup-remember-me'),
                        value: viewModel.rememberMe,
                        onChanged: (value) =>
                            viewModel.toggleRememberMe(value ?? false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.rememberMe,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: tokens.heading,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              strings.rememberMeHelper,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.35,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              NsPrimaryButton(
                key: const Key('profile-setup-save'),
                label: strings.profileSetupSave,
                icon: Icons.check_rounded,
                isLoading: viewModel.saving,
                onPressed: () => _save(context, viewModel),
              ),
              if (onSignOut != null) ...[
                const SizedBox(height: 10),
                TextButton(
                  key: const Key('profile-setup-sign-out'),
                  onPressed: viewModel.saving
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          onSignOut?.call();
                        },
                  child: Text(
                    strings.profileSetupSignOut,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: tokens.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
