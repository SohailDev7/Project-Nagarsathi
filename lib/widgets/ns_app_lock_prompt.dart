import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../repo/biometric_service.dart';
import '../repo/session_service.dart';
import '../constants/app_theme.dart';
import '../viewmodel/app_lock_offer_view_model.dart';
import 'ns_ios_alert.dart';

/// Offers to protect a newly remembered session with the phone's own lock.
///
/// Called right after the citizen or staff member chooses Remember me. The
/// alert is skipped entirely when the phone has no fingerprint, face scan, or
/// screen lock set up, because App Lock would have nothing to check against.
Future<bool> showAppLockOffer({
  required BuildContext context,
  bool isStaff = false,
  SessionService sessionService = const SessionService(),
  BiometricService? biometricService,
}) async {
  final viewModel = AppLockOfferViewModel(
    isStaff: isStaff,
    sessionService: sessionService,
    biometricService: biometricService,
  );
  final shouldOffer = await viewModel.prepare();
  if (!context.mounted || !shouldOffer) return false;

  final wantsLock = await showNsIosAlert(
    context: context,
    eyebrow: isStaff ? 'ADD STAFF SECURITY' : 'ADD APP SECURITY',
    icon: _headerIcon(viewModel.availability!),
    title: 'Lock NagarSathi with your device?',
    message:
        'Remember me keeps this session signed in. Add one more step so only '
        'you can open it — using the same face scan, fingerprint, or screen '
        'lock PIN you already use to unlock your phone.',
    content: _OfferDetails(availability: viewModel.availability!),
    cancelLabel: 'Not now',
    confirmLabel: 'Turn on app lock',
  );
  if (wantsLock != true || !context.mounted) return false;

  HapticFeedback.selectionClick();
  final outcome = await viewModel.enable();
  if (context.mounted && outcome.message != null) {
    _showSnack(context, outcome.message!);
  }
  return outcome.enabled;
}

void _showSnack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
}

IconData _headerIcon(BiometricAvailability availability) {
  if (availability.hasFace) return Icons.face_rounded;
  if (availability.hasFingerprint) return Icons.fingerprint_rounded;
  if (availability.hasIris) return Icons.remove_red_eye_rounded;
  return Icons.pin_rounded;
}

/// The methods available on this phone, shown as quiet pills inside the alert.
class _OfferDetails extends StatelessWidget {
  const _OfferDetails({required this.availability});

  final BiometricAvailability availability;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: _methodPills(),
        ),
        const SizedBox(height: 12),
        Text(
          'NagarSathi never sees or stores your face, fingerprint, or PIN. '
          'Your phone checks them locally.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            height: 1.35,
            fontWeight: FontWeight.w400,
            color: tokens.muted,
          ),
        ),
      ],
    );
  }

  List<Widget> _methodPills() {
    return <Widget>[
      if (availability.hasFace)
        const _MethodPill(icon: Icons.face_rounded, label: 'Face scan'),
      if (availability.hasFingerprint)
        const _MethodPill(icon: Icons.fingerprint_rounded, label: 'Fingerprint'),
      if (availability.hasIris)
        const _MethodPill(icon: Icons.remove_red_eye_rounded, label: 'Iris'),
      if (availability.hasGenericBiometric)
        const _MethodPill(icon: Icons.security_rounded, label: 'Biometric'),
      if (availability.deviceSupported)
        const _MethodPill(
          icon: Icons.pin_rounded,
          label: 'Screen lock PIN',
        ),
    ];
  }
}

class _MethodPill extends StatelessWidget {
  const _MethodPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: tokens.accentText),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: tokens.ink,
            ),
          ),
        ],
      ),
    );
  }
}
