import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'constants/app_locale.dart';
import 'constants/app_strings.dart';
import 'constants/language_controller.dart';
import 'view/app_lock_screen.dart';
import 'view/home_screen.dart';
import 'view/login_screen.dart';
import 'view/municipality_home_screen.dart';
import 'view/staff_home_screen.dart';
import 'view/superadmin_home_screen.dart';
import 'view/ward_officer_management_screen.dart';
import 'repo/account_switcher_service.dart';
import 'repo/auth_service.dart';
import 'repo/category_service.dart';
import 'repo/firebase_bootstrap.dart';
import 'repo/push_service.dart';
import 'repo/emergency_alert_coordinator.dart';
import 'repo/emergency_alert_service.dart';
import 'repo/push_token_service.dart';
import 'repo/report_service.dart';
import 'repo/report_notification_service.dart';
import 'repo/session_service.dart';
import 'repo/staff_auth_service.dart';
import 'constants/app_theme.dart';
import 'constants/theme_controller.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/ns_email_verification_gate.dart';
import 'widgets/ns_launch_animation.dart';
import 'widgets/update_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // US-27: register the FCM background handler before runApp. A terminated
  // launch runs only this handler, before any login screen exists.
  FirebaseMessaging.onBackgroundMessage(nagarSathiBackgroundPush);

  // Only these two cheap preference reads block the first frame. Firebase and
  // the remembered-session checks can wait on Firestore for seconds, so they
  // run behind the launch animation instead of behind a blank native window.
  await Future.wait([
    ThemeController.instance.load(),
    LanguageController.instance.load(),
  ]);

  runApp(_NagarSathiLauncher(startup: _resolveStartup()));
}

/// The screen the app opens on, once the start-up work has finished.
class _Startup {
  const _Startup({
    required this.startSignedIn,
    this.staffSession,
    this.appLockEnabled = false,
  });

  final bool startSignedIn;
  final StaffSession? staffSession;
  final bool appLockEnabled;
}

Future<_Startup> _resolveStartup() async {
  await FirebaseBootstrap.initialize();

  // Keep the shared issue-category catalogue live for every signed-in
  // citizen, so a super-admin rename or a new category reaches this app
  // without a restart.
  CategoryService.instance.watch().ignore();

  // Honour "Remember me on this device" before the first frame. Firebase keeps
  // its session on disk; when the user opted out we clear it and start at
  // the sign-in screen instead.
  final rememberMe = await const SessionService().loadRememberMe();
  User? sessionUser;
  if (AuthService.isConfigured) {
    try {
      sessionUser = FirebaseAuth.instance.currentUser;
    } catch (_) {
      // Auth plugin unavailable; treat it as signed out.
    }
  }
  final hasSession = sessionUser != null;
  if (hasSession && !rememberMe) {
    await Future.wait([
      const AuthService().signOut(),
      const SessionService().clearStaffSession(),
    ]);
  }
  final startSignedIn = hasSession && rememberMe;
  StaffSession? staffSession;
  var appLockEnabled = false;
  if (!startSignedIn) {
    // App Lock only protects an active remembered session.
    await const SessionService().saveAppLock(false);
  } else {
    final results = await Future.wait<Object?>([
      const SessionService().loadStaffSession(),
      const SessionService().loadAppLock(),
    ]);
    staffSession = results[0] as StaffSession?;
    appLockEnabled = (results[1] as bool?) ?? false;

    // The remembered session can belong to a different account than the one
    // currently signed in — a super admin signs out and a ward officer signs in
    // without "Remember device" — and its stored role is then stale. Always
    // rebuild the role from the live Firebase account plus its Firestore record
    // so a leftover flag cannot open the wrong console.
    if (staffSession != null) {
      String? liveEmail;
      String? livePhone;
      try {
        final liveUser = FirebaseAuth.instance.currentUser;
        liveEmail = liveUser?.email?.trim().toLowerCase();
        livePhone = liveUser?.phoneNumber?.trim();
      } catch (_) {
        // Auth plugin unavailable; keep the remembered identifier.
      }
      final hasLiveEmail = liveEmail != null && liveEmail.isNotEmpty;
      final hasLivePhone = livePhone != null && livePhone.isNotEmpty;
      final identifier = hasLiveEmail
          ? liveEmail
          : (hasLivePhone && staffSession.isPhone)
          ? livePhone
          : staffSession.identifier;
      final isPhone = !hasLiveEmail && staffSession.isPhone;
      await StaffAuthService.loadSuperAdminEmails();
      final isSuperAdmin =
          StaffAuthService.isSuperAdminEmail(liveEmail) ||
          StaffAuthService.isSuperAdminEmail(identifier) ||
          await const StaffAuthService().hasSuperAdminRecord();
      final municipality =
          StaffAuthService.municipalityForEmail(liveEmail) ??
          StaffAuthService.municipalityForEmail(identifier);
      if (!isSuperAdmin &&
          municipality == null &&
          !await const StaffAuthService().hasOfficerRecord()) {
        // A remembered session that is no longer an active ward officer (for
        // example a removed field worker account) must not open the console.
        await StaffAuthService.signOut();
        await const SessionService().clearStaffSession();
        staffSession = null;
      } else if (identifier != staffSession.identifier ||
          isPhone != staffSession.isPhone ||
          isSuperAdmin != staffSession.isSuperAdmin ||
          municipality != staffSession.municipality) {
        staffSession = StaffSession(
          identifier: identifier,
          isPhone: isPhone,
          mustChangePassword: staffSession.mustChangePassword,
          isSuperAdmin: isSuperAdmin,
          municipality: municipality,
        );
        await const SessionService().saveStaffSession(
          identifier: identifier,
          isPhone: isPhone,
          isSuperAdmin: isSuperAdmin,
          municipality: municipality,
        );
      }
    }
  }

  // US-27: a signed-in citizen keeps this Android device registered for push.
  // A denial or a missing token only logs a reason; start-up still continues.
  // A staff session stores no citizen token. US-38: an active ward officer or
  // field worker registers as an emergency responder instead.
  if (startSignedIn && staffSession == null) {
    unawaited(
      PushTokenService.instance.startForSignedInUser(isStaff: false),
    );
    unawaited(ReportService.instance.flushPendingEmergencyDispatches());
  } else if (staffSession != null && !staffSession.isSuperAdmin) {
    unawaited(PushTokenService.instance.startForSignedInResponder());
  }

  return _Startup(
    startSignedIn: startSignedIn,
    staffSession: staffSession,
    appLockEnabled: appLockEnabled,
  );
}

/// Plays the launch animation from the first frame while [_resolveStartup]
/// finishes, then hands over to the real app.
class _NagarSathiLauncher extends StatefulWidget {
  const _NagarSathiLauncher({required this.startup});

  final Future<_Startup> startup;

  @override
  State<_NagarSathiLauncher> createState() => _NagarSathiLauncherState();
}

class _NagarSathiLauncherState extends State<_NagarSathiLauncher> {
  _Startup? _startup;

  /// Built once so the curtain paints with the brand palette even before a
  /// MaterialApp exists (and without rebuilding a ThemeData every frame).
  ///
  /// The cold-start splash is deliberately not theme responsive: it always
  /// plays the normal light brand palette, so a dark-mode launch opens on the
  /// same splash as a light one and only the screen behind it is dark.
  late final ThemeData _splashTheme = buildAppTheme(
    brightness: Brightness.light,
  );

  @override
  void initState() {
    super.initState();
    widget.startup.then(
      (startup) {
        if (!mounted) return;
        setState(() => _startup = startup);
      },
      onError: (Object error) {
        // Never strand the citizen on the animation: fall back to sign-in.
        debugPrint('Start-up failed: $error');
        if (!mounted) return;
        setState(() => _startup = const _Startup(startSignedIn: false));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final startup = _startup;
    return Theme(
      data: _splashTheme,
      child: NsLaunchAnimation(
        enabled: true,
        ready: startup != null,
        child: startup == null
            ? const SizedBox.shrink()
            : NagarSathiApp(
                startSignedIn: startup.startSignedIn,
                initialStaffSession: startup.staffSession,
                appLockEnabled: startup.appLockEnabled,
              ),
      ),
    );
  }
}

class NagarSathiApp extends StatefulWidget {
  const NagarSathiApp({
    super.key,
    this.themeController,
    this.languageController,
    this.startSignedIn = false,
    this.initialStaffSession,
    this.appLockEnabled = false,
  });

  /// Injectable for tests; defaults to the app-wide controller.
  final ThemeController? themeController;
  final LanguageController? languageController;

  /// Opens the citizen home when a remembered Firebase session already exists.
  final bool startSignedIn;

  /// Restores a remembered staff/admin workspace if present.
  final StaffSession? initialStaffSession;

  /// Whether the remembered session must pass the phone's biometric or screen
  /// lock check before it opens.
  final bool appLockEnabled;

  @override
  State<NagarSathiApp> createState() => _NagarSathiAppState();
}

class _NagarSathiAppState extends State<NagarSathiApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // US-27: report notification taps open the public timeline on this navigator.
    ReportNotificationCoordinator.instance.attach(_navigatorKey);
    // US-38: responder emergency alert taps open the emergency modal here.
    EmergencyAlertCoordinator.instance.attach(_navigatorKey);
    EmergencyAlertCoordinator.instance.onAlertClosed =
        EmergencyAlertService.instance.cancelNotification;
  }

  /// Built once: the start screen depends only on the arguments this widget was
  /// created with. Recomputing it on every theme or language rebuild made the
  /// Navigator swap its route child mid-transition, which reparents GlobalKeys
  /// ("Duplicate GlobalKey detected in widget tree").
  late final Widget _home = _buildHome();

  ThemeController get _themeController =>
      widget.themeController ?? ThemeController.instance;

  LanguageController get _languageController =>
      widget.languageController ?? LanguageController.instance;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: _themeController,
      builder: (context, mode, _) {
        return ValueListenableBuilder<AppLocale>(
          valueListenable: _languageController,
          builder: (context, locale, _) {
            final strings = AppStrings.forLocale(locale);
            return AppStringsScope(
              strings: strings,
              child: MaterialApp(
                title: strings.appName,
                debugShowCheckedModeBanner: false,
                navigatorKey: _navigatorKey,
                locale: locale.locale,
                supportedLocales: const [
                  Locale('en', 'US'),
                  Locale('ne', 'NP'),
                ],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                theme: buildAppTheme(brightness: Brightness.light),
                darkTheme: buildAppTheme(brightness: Brightness.dark),
                themeMode: mode,
                themeAnimationDuration: const Duration(milliseconds: 260),
                themeAnimationCurve: Curves.easeOutCubic,
                routes: {
                  WardOfficerManagementScreen.routeName: (_) =>
                      const WardOfficerManagementScreen(),
                },
                builder: (context, child) =>
                    AnnotatedRegion<SystemUiOverlayStyle>(
                      value: _overlayStyle(context),
                      child: UpdateGate(
                        navigatorKey: _navigatorKey,
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                home: _home,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHome() {
    final staffSession = widget.initialStaffSession;
    final hasRememberedSession = staffSession != null || widget.startSignedIn;

    final Widget signedInHome = staffSession == null
        ? const HomeScreen()
        : staffSession.municipality != null
        ? MunicipalityHomeScreen(
            staffIdentifier: staffSession.identifier,
            municipality: staffSession.municipality!,
          )
        : staffSession.isSuperAdmin
        ? SuperAdminHomeScreen(staffIdentifier: staffSession.identifier)
        : StaffHomeScreen(
            staffIdentifier: staffSession.identifier,
            isPhone: staffSession.isPhone,
          );

    if (!hasRememberedSession) {
      return LoginScreen(
        themeController: _themeController,
        languageController: _languageController,
      );
    }

    // The gate re-locks a running session after a spell in the background.
    Widget gatedHome = AppLockGate(
      isStaff: staffSession != null,
      child: signedInHome,
    );

    // Citizens must confirm their email before using the app. Staff accounts
    // are managed by the municipality and are not part of this gate.
    if (staffSession == null) {
      gatedHome = NsEmailVerificationGate(
        onSignOut: _returnToSignIn,
        child: gatedHome,
      );
    }

    if (!widget.appLockEnabled) return gatedHome;

    // Cold start: show the lock first, then hand over to the gated home.
    return AppLockScreen(
      isStaff: staffSession != null,
      target: (_) => gatedHome,
    );
  }

  void _returnToSignIn() {
    AccountSwitcherService.instance.clearAll();
    _navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => LoginScreen(
          themeController: _themeController,
          languageController: _languageController,
        ),
      ),
      (route) => false,
    );
  }

  SystemUiOverlayStyle _overlayStyle(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barColor = NsColors.of(context).background;

    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      // iOS reads the status-bar *background* brightness.
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: barColor,
      systemNavigationBarDividerColor: barColor,
      systemNavigationBarIconBrightness: isDark
          ? Brightness.light
          : Brightness.dark,
    );
  }
}
