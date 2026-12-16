import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../model/app_update.dart';
import '../repo/update_service.dart';
import '../constants/app_theme.dart';
import 'ns_logo.dart';
import 'ns_primary_button.dart';
import '../viewmodel/update_dialog_view_model.dart';

/// How long the user must press and hold outside the sheet to cancel.
const _holdToCancelDuration = Duration(seconds: 3);

Future<void> showUpdateDialog({
  required BuildContext context,
  required AppUpdate update,
  required UpdateService service,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Update available',
    barrierColor: Colors.black.withValues(alpha: 0.58),
    transitionDuration: const Duration(milliseconds: 240),
    pageBuilder: (context, animation, secondaryAnimation) =>
        UpdateDialog(update: update, service: service),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key, required this.update, required this.service});

  final AppUpdate update;
  final UpdateService service;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<UpdateDialogViewModel>(
      create: (_) =>
          UpdateDialogViewModel(update: update, service: service)..start(),
      child: const _UpdateDialogView(),
    );
  }
}

class _UpdateDialogView extends StatefulWidget {
  const _UpdateDialogView();

  @override
  State<_UpdateDialogView> createState() => _UpdateDialogViewState();
}

class _UpdateDialogViewState extends State<_UpdateDialogView>
    with SingleTickerProviderStateMixin {
  late final UpdateDialogViewModel _viewModel;

  /// Drives the press-and-hold timer for the tap-outside gesture.
  late final AnimationController _hold =
      AnimationController(vsync: this, duration: _holdToCancelDuration)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _cancelUpdate();
        });

  @override
  void initState() {
    super.initState();
    _viewModel = context.read<UpdateDialogViewModel>();
  }

  @override
  void dispose() {
    _hold.dispose();
    super.dispose();
  }

  Future<void> _updateNow() async {
    final outcome = await _viewModel.updateNow();
    if (!mounted || outcome != UpdateDownloadOutcome.installed) return;
    if (!_viewModel.update.isPriority) Navigator.of(context).pop();
  }

  Future<void> _openInstaller() => _viewModel.openInstaller();

  Future<void> _later() async {
    await _viewModel.later();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _openReleasePage() => _viewModel.openReleasePage();

  void _startHold() {
    if (!_viewModel.canHoldToCancel) return;
    _hold.forward(from: _hold.value);
  }

  void _endHold() {
    if (!_viewModel.canHoldToCancel) return;
    if (_hold.value > 0 && _hold.status != AnimationStatus.completed) {
      _hold.animateBack(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _cancelUpdate() {
    _hold.value = 0;
    _viewModel.cancelDownload();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<UpdateDialogViewModel>();
    final canHoldToCancel = viewModel.canHoldToCancel;

    return PopScope(
      canPop: !viewModel.update.isPriority,
      // The sheet is built as a full-screen route rather than a Dialog, so it
      // needs its own Material ancestor; without one Flutter falls back to the
      // yellow double-underline debug text style.
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            // Everything outside the card: no taps dismiss it, but a deliberate
            // three-second hold does — accidental touches can't cancel anything.
            if (canHoldToCancel)
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _startHold(),
                  onPointerUp: (_) => _endHold(),
                  onPointerCancel: (_) => _endHold(),
                  child: const SizedBox.expand(),
                ),
              ),
            Positioned.fill(
              child: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: _card(viewModel),
                    ),
                  ),
                ),
              ),
            ),
            if (canHoldToCancel)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(child: _holdIndicator()),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {},
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(viewModel),
              const SizedBox(height: 20),
              Text(
                viewModel.update.isPriority
                    ? 'Update required'
                    : 'Update available',
                style: TextStyle(
                  fontSize: 25,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: tokens.heading,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                viewModel.update.isPriority
                    ? 'NagarSathi ${viewModel.update.version.display} must be '
                          'installed to keep using the app.'
                    : viewModel.readyFromBackground
                    ? 'NagarSathi ${viewModel.update.version.display} was '
                          'downloaded in the background and is ready to '
                          'install.'
                    : 'NagarSathi ${viewModel.update.version.display} is ready. '
                          'Download is ${viewModel.sizeLabel}.',
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.5,
                  fontWeight: FontWeight.w400,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 18),
              _whatsNew(viewModel),
              const SizedBox(height: 14),
              if (viewModel.downloading)
                _downloadingBlock(viewModel)
              else if (viewModel.installerOpened)
                _installerBlock(viewModel)
              else
                ..._idleBlock(viewModel),
              if (viewModel.canHoldToCancel) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.touch_app_outlined,
                      size: 14,
                      color: tokens.muted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Hold outside for 3s to cancel',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: tokens.muted.withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        const NsLogo(size: 44),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NagarSathi',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Version ${viewModel.update.version.display}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w400,
                  color: tokens.muted,
                ),
              ),
            ],
          ),
        ),
        _Badge(
          label: viewModel.update.isPriority ? 'Required' : 'New',
          urgent: viewModel.update.isPriority,
        ),
      ],
    );
  }

  Widget _whatsNew(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.auto_awesome_outlined,
                size: 14,
                color: tokens.accentText,
              ),
              const SizedBox(width: 7),
              Text(
                "What's new",
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.accentText,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            viewModel.notes,
            maxLines: 6,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              fontWeight: FontWeight.w400,
              color: tokens.ink.withValues(alpha: 0.78),
            ),
          ),
        ],
      ),
    );
  }

  Widget _downloadingBlock(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Downloading',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            const Spacer(),
            Text(
              '${(viewModel.progress * 100).round()}%',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: tokens.accentText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: viewModel.progress == 0 ? null : viewModel.progress,
            minHeight: 8,
            backgroundColor: tokens.hairline,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        const SizedBox(height: 14),
        const _NoticeRow(
          icon: Icons.phone_iphone_rounded,
          title: 'Keep NagarSathi open',
          detail: 'The download stops if you switch apps or lock the screen.',
        ),
      ],
    );
  }

  Widget _installerBlock(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: tokens.mint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: tokens.accentText.withValues(alpha: 0.18),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: tokens.accentText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'The Android installer is open. Follow the prompts to finish '
                  'updating.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: tokens.accentText,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        NsPrimaryButton(
          label: 'Open installer',
          onPressed: _openInstaller,
          icon: Icons.open_in_new_rounded,
        ),
        if (viewModel.update.isPriority) ...[
          const SizedBox(height: 12),
          Text(
            'This update is required to keep using NagarSathi.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: tokens.muted,
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _idleBlock(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);
    final hasError = viewModel.error != null;
    return [
      if (hasError) ...[
        _ErrorBox(message: viewModel.error!),
        const SizedBox(height: 14),
      ],
      if (viewModel.readyFromBackground)
        const _NoticeRow(
          icon: Icons.download_done_rounded,
          title: 'Already downloaded',
          detail:
              'NagarSathi fetched this update while the app was closed, so '
              'installing only takes a moment.',
        )
      else ...[
        const _NoticeRow(
          icon: Icons.wifi_rounded,
          title: 'Use Wi-Fi if you can',
          detail: 'A mobile-data download of this update may cost you.',
        ),
        const SizedBox(height: 8),
        const _NoticeRow(
          icon: Icons.phone_iphone_rounded,
          title: 'Keep NagarSathi open',
          detail: "Don't switch apps until the installer appears.",
        ),
      ],
      const SizedBox(height: 18),
      if (viewModel.update.isPriority) ...[
        NsPrimaryButton(
          label: viewModel.readyFromBackground
              ? 'Install update'
              : (hasError ? 'Try again' : 'Update now'),
          onPressed: _updateNow,
          icon: viewModel.readyFromBackground
              ? Icons.system_update_alt_rounded
              : Icons.download_rounded,
        ),
        const SizedBox(height: 12),
        Text(
          'This update is required to keep using NagarSathi.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
      ] else
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 54,
                child: OutlinedButton(
                  onPressed: _later,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.ink,
                    backgroundColor: tokens.surfaceSoft,
                    side: BorderSide(color: tokens.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('Later'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: NsPrimaryButton(
                label: viewModel.readyFromBackground
                    ? 'Install'
                    : (hasError ? 'Retry' : 'Update'),
                onPressed: _updateNow,
              ),
            ),
          ],
        ),
      if (hasError) ...[
        const SizedBox(height: 4),
        Center(
          child: TextButton(
            onPressed: _openReleasePage,
            child: const Text('Download from GitHub'),
          ),
        ),
      ],
    ];
  }

  Widget _holdIndicator() {
    final tokens = NsColors.of(context);

    return AnimatedBuilder(
      animation: _hold,
      builder: (context, child) {
        final value = _hold.value;
        if (value == 0) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: tokens.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      value: value,
                      strokeWidth: 2.4,
                      backgroundColor: tokens.border,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    value >= 1 ? 'Cancelling…' : 'Keep holding to cancel',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.urgent});

  final String label;
  final bool urgent;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: urgent ? scheme.secondaryContainer : tokens.mint,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: urgent ? scheme.onSecondaryContainer : tokens.accentText,
          letterSpacing: 0.1,
        ),
      ),
    );
  }
}

class _NoticeRow extends StatelessWidget {
  const _NoticeRow({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: tokens.accentText),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final errorColor = tokens.errorBorder;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: errorColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: errorColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                fontWeight: FontWeight.w500,
                color: errorColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
