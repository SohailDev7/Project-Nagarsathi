import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../constants/app_theme.dart';
import '../model/app_update.dart';
import '../repo/update_service.dart';
import '../viewmodel/update_dialog_view_model.dart';
import 'ns_logo.dart';
import 'ns_primary_button.dart';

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
    barrierColor: Colors.black.withValues(alpha: 0.56),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (context, animation, secondaryAnimation) =>
        UpdateDialog(update: update, service: service),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      if (reduceMotion) {
        return FadeTransition(opacity: animation, child: child);
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.05),
            end: Offset.zero,
          ).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
            child: child,
          ),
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
  late final PageController _pageController;
  int _page = 0;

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
    final pageCount = _viewModel.whatsNewPages.length;
    _pageController = PageController(
      viewportFraction: pageCount > 1 ? 0.9 : 1,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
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

  void _goToPage(int index) {
    if (index == _page) return;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion) {
      _pageController.jumpToPage(index);
    } else {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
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
                      horizontal: 16,
                      vertical: 24,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pages = viewModel.whatsNewPages;

    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: tokens.border),
        boxShadow: [
          BoxShadow(
            color: tokens.shadow.withValues(alpha: isDark ? 0.55 : 0.18),
            blurRadius: 38,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {},
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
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
                  fontSize: 27,
                  height: 1.12,
                  fontWeight: FontWeight.w800,
                  color: tokens.heading,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _subtitle(viewModel),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  fontWeight: FontWeight.w400,
                  color: tokens.muted,
                ),
              ),
              const SizedBox(height: 18),
              _whatsNew(viewModel, pages),
              const SizedBox(height: 16),
              if (viewModel.downloading)
                _downloadingBlock(viewModel)
              else if (viewModel.installerOpened)
                _installerBlock(viewModel)
              else
                ..._idleBlock(viewModel),
              if (viewModel.canHoldToCancel) ...[
                const SizedBox(height: 14),
                _holdHint(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _subtitle(UpdateDialogViewModel viewModel) {
    final version = viewModel.update.version.display;
    if (viewModel.update.isPriority) {
      return 'Install version $version to keep using NagarSathi.';
    }
    if (viewModel.readyFromBackground) {
      return 'Version $version is ready to install. The download finished '
          'in the background.';
    }
    final size = viewModel.update.sizeLabel;
    if (size.isEmpty) return 'Version $version is ready to install.';
    return 'Version $version is ready to install. The download is $size.';
  }

  Widget _header(UpdateDialogViewModel viewModel) {
    final tokens = NsColors.of(context);

    return Row(
      children: [
        const NsLogo(size: 40),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NagarSathi',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                  letterSpacing: -0.2,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                'Version ${viewModel.update.version.display}',
                style: TextStyle(
                  fontSize: 12.5,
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

  Widget _whatsNew(UpdateDialogViewModel viewModel, List<String> pages) {
    final tokens = NsColors.of(context);
    final multiple = pages.length > 1;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.7);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 10),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: tokens.mint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 13,
                    color: tokens.accentText,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  "What's new",
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: tokens.accentText,
                    letterSpacing: 0.1,
                  ),
                ),
                const Spacer(),
                if (multiple)
                  Text(
                    '${_page + 1} of ${pages.length}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tokens.muted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 128 + (textScale - 1) * 56,
            child: PageView.builder(
              controller: _pageController,
              itemCount: pages.length,
              onPageChanged: (index) {
                if (!mounted) return;
                setState(() => _page = index);
                if (!reduceMotion) HapticFeedback.selectionClick();
              },
              itemBuilder: (context, index) {
                final current = index == _page;
                return Semantics(
                  label: 'What\'s new, page ${index + 1} of ${pages.length}',
                  child: AnimatedScale(
                    scale: current ? 1 : 0.96,
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: Padding(
                      padding: EdgeInsets.only(right: multiple ? 10 : 0),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(15, 13, 15, 13),
                        decoration: BoxDecoration(
                          color: tokens.surface,
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: tokens.border),
                        ),
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          child: Text(
                            pages[index],
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.45,
                              fontWeight: FontWeight.w500,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (multiple) ...[
            const SizedBox(height: 4),
            Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    _PageDot(
                      active: i == _page,
                      label: 'Show update ${i + 1} of ${pages.length}',
                      onTap: () => _goToPage(i),
                    ),
                ],
              ),
            ),
          ] else
            const SizedBox(height: 4),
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
              'Downloading update',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
            const Spacer(),
            Text(
              '${(viewModel.progress * 100).round()}%',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: tokens.accentText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: viewModel.progress == 0 ? null : viewModel.progress,
            minHeight: 7,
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
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: tokens.accentText.withValues(alpha: 0.16),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.check_circle_rounded,
                size: 19,
                color: tokens.accentText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'The Android installer is open. Follow the prompts to finish '
                  'updating.',
                  style: TextStyle(
                    fontSize: 13.5,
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
          applePill: true,
          height: 52,
        ),
        if (viewModel.update.isPriority) ...[
          const SizedBox(height: 12),
          _requiredFootnote(),
        ],
      ],
    );
  }

  List<Widget> _idleBlock(UpdateDialogViewModel viewModel) {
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
          applePill: true,
          height: 52,
        ),
        const SizedBox(height: 12),
        _requiredFootnote(),
      ] else
        Row(
          children: [
            Expanded(
              child: _SecondaryButton(
                label: 'Later',
                onPressed: _later,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: NsPrimaryButton(
                label: viewModel.readyFromBackground
                    ? 'Install'
                    : (hasError ? 'Retry' : 'Update'),
                onPressed: _updateNow,
                applePill: true,
                height: 52,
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

  Widget _requiredFootnote() {
    final tokens = NsColors.of(context);
    return Text(
      'This update is required to keep using NagarSathi.',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 12.5,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: tokens.muted,
      ),
    );
  }

  Widget _holdHint() {
    final tokens = NsColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.touch_app_outlined, size: 14, color: tokens.muted),
        const SizedBox(width: 6),
        Text(
          'Hold outside for 3s to cancel',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }

  Widget _holdIndicator() {
    final tokens = NsColors.of(context);

    return AnimatedBuilder(
      animation: _hold,
      builder: (context, child) {
        final value = _hold.value;
        if (value == 0) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.surface,
                borderRadius: BorderRadius.circular(999),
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
                      fontSize: 13,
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

class _SecondaryButton extends StatefulWidget {
  const _SecondaryButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  State<_SecondaryButton> createState() => _SecondaryButtonState();
}

class _SecondaryButtonState extends State<_SecondaryButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          HapticFeedback.selectionClick();
          setState(() => _pressed = true);
        },
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _pressed && !reduceMotion ? 0.975 : 1,
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tokens.surfaceSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: tokens.border),
            ),
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageDot extends StatelessWidget {
  const _PageDot({
    required this.active,
    required this.label,
    required this.onTap,
  });

  final bool active;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 36,
          child: Center(
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              width: active ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: active ? tokens.accentText : tokens.muted,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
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
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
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
      padding: const EdgeInsets.fromLTRB(12, 11, 13, 12),
      decoration: BoxDecoration(
        color: tokens.background,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: tokens.mint, shape: BoxShape.circle),
            child: Icon(icon, size: 15, color: tokens.accentText),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 13,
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
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 19, color: errorColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13.5,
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
