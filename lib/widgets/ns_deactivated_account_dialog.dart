import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../repo/auth_service.dart';
import '../constants/app_theme.dart';
import 'ns_outline_button.dart';
import 'ns_primary_button.dart';
import '../viewmodel/deactivated_account_view_model.dart';

export '../viewmodel/deactivated_account_view_model.dart'
    show DeactivatedAccountChoice, formatDeletionDate;

/// Shown while a citizen whose account is inside its 30-day deletion window
/// signs in, before the app opens. The citizen either logs in (which cancels
/// the deletion and restores the account) or keeps the deactivation going.
Future<DeactivatedAccountChoice?> showDeactivatedAccountDialog({
  required BuildContext context,
  required CitizenDeletionState state,
  required AuthService authService,
}) {
  return showDialog<DeactivatedAccountChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: _DeactivatedAccountDialog(state: state, authService: authService),
    ),
  );
}

class _DeactivatedAccountDialog extends StatelessWidget {
  const _DeactivatedAccountDialog({
    required this.state,
    required this.authService,
  });

  final CitizenDeletionState state;
  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<DeactivatedAccountViewModel>(
      create: (_) =>
          DeactivatedAccountViewModel(state: state, authService: authService),
      child: const _DeactivatedAccountDialogView(),
    );
  }
}

class _DeactivatedAccountDialogView extends StatelessWidget {
  const _DeactivatedAccountDialogView();

  Future<void> _logIn(
    BuildContext context,
    DeactivatedAccountViewModel viewModel,
  ) async {
    final choice = await viewModel.logIn();
    if (choice == null || !context.mounted) return;
    Navigator.of(context).pop(choice);
  }

  void _continueDeactivation(
    BuildContext context,
    DeactivatedAccountViewModel viewModel,
  ) {
    final choice = viewModel.continueDeactivation();
    if (choice == null) return;
    Navigator.of(context).pop(choice);
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<DeactivatedAccountViewModel>();
    final tokens = NsColors.of(context);
    return Dialog(
      backgroundColor: tokens.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NsTokens.cardRadius),
        side: BorderSide(
          color: tokens.errorBorder,
          width: NsTokens.borderWidth,
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.hourglass_bottom_rounded,
              size: 44,
              color: tokens.errorBorder,
            ),
            const SizedBox(height: 12),
            Text(
              'Your account is being processed for deletion',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                height: 1.2,
                fontWeight: FontWeight.w900,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'You asked us to delete this account, so it is deactivated. '
              '${viewModel.schedule} Logging in cancels the deletion and '
              'restores your account.',
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.ink, height: 1.5),
            ),
            if (viewModel.error != null) ...[
              const SizedBox(height: 14),
              Semantics(
                liveRegion: true,
                child: Text(
                  viewModel.error!,
                  key: const Key('deactivated-account-error'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            const SizedBox(height: 22),
            NsPrimaryButton(
              key: const Key('deactivated-log-in'),
              label: 'Log in',
              icon: Icons.login_rounded,
              isLoading: viewModel.busy,
              onPressed: () => _logIn(context, viewModel),
            ),
            const SizedBox(height: 12),
            NsOutlineButton(
              key: const Key('deactivated-continue'),
              label: 'Continue deactivation',
              onPressed: viewModel.busy
                  ? null
                  : () => _continueDeactivation(context, viewModel),
            ),
            const SizedBox(height: 10),
            Text(
              'Logging in stops the deletion. Continuing keeps the account '
              'deactivated and it is deleted when the 30 days end.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: tokens.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
