import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/auth_controller.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_theme.dart';
import '../data/api/api_app_repository.dart';
import '../data/api/api_config.dart';
import '../data/api/office_api_client.dart';
import '../data/notify/checkout_reminder.dart';
import '../data/notify/phone_notifications.dart';
import '../repositories/app_repository.dart';
import '../repositories/mock_app_repository.dart';
import 'router.dart';

class HrmMatainjaApp extends StatefulWidget {
  const HrmMatainjaApp({super.key});

  @override
  State<HrmMatainjaApp> createState() => _HrmMatainjaAppState();
}

class _HrmMatainjaAppState extends State<HrmMatainjaApp> with WidgetsBindingObserver {
  // Real backend (default) or bundled mock data — see ApiConfig.
  // A 401 on any authenticated request clears the token and routes to login.
  late final OfficeApi? _api = ApiConfig.useApi
      ? OfficeApi(
          baseUrl: ApiConfig.baseUrl,
          onUnauthorized: () => _auth.handleUnauthorized(),
        )
      : null;

  late final AuthController _auth = AuthController(api: _api);
  late final AppRepository _repo =
      _api != null ? ApiAppRepository(_api) : MockAppRepository();
  late final AppController _app = AppController(_repo);
  late final _router = buildRouter(_auth);
  ThemeData _theme = AppTheme.current();

  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<String>? _writeErrorSub;
  PhoneNotifications? _phone;
  late final CheckoutReminder _reminder = CheckoutReminder(app: _app, auth: _auth);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_auth.loadPreferences());
    _auth.addListener(_onDarkModeChanged);
    final api = _api;
    if (api != null) {
      // Phone notifications from the server's list, no push service needed.
      final phone = PhoneNotifications(api: api, auth: _auth, app: _app, router: _router, onForeground: _showPushBanner);
      _phone = phone;
      // The reminder shares the plugin PhoneNotifications initializes.
      unawaited(phone.start().then((_) => _reminder.start()));
    } else {
      unawaited(_reminder.start(initialize: true));
    }
    // Any save the server rejected: the controller already rolled the local
    // change back, so tell the user why.
    _writeErrorSub = _app.writeErrors.listen((msg) {
      final m = _messengerKey.currentState;
      if (m == null) return;
      m.hideCurrentSnackBar();
      m.showSnackBar(SnackBar(
        content: Row(children: [
          const Icon(Icons.error_outline, color: Colors.white, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(msg)),
        ]),
        backgroundColor: AppColors.danger,
      ));
    });
  }

  /// Settings > Dark mode. Most widgets read [AppColors] directly rather than
  /// through Theme, so after switching the colours every element is marked
  /// for rebuild: the whole app repaints in the new mode, keeping its state
  /// (current screen, scroll positions, typed text).
  void _onDarkModeChanged() {
    if (_auth.darkMode == AppColors.isDark) return;
    AppColors.isDark = _auth.darkMode;
    setState(() => _theme = AppTheme.current());
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }
    (context as Element).visitChildren(rebuild);
  }

  /// A notification that arrives while the app is open.
  void _showPushBanner(String title, String body, VoidCallback open) {
    final m = _messengerKey.currentState;
    if (m == null) return;
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 5),
      content: Row(children: [
        const Icon(Icons.notifications_active_outlined, color: Colors.white, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (body.isNotEmpty) Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
      action: SnackBarAction(label: 'View', textColor: Colors.white, onPressed: open),
    ));
  }

  DateTime? _pausedAt;

  /// Returning to the app after a while refetches everything (bypassing the
  /// response cache), so changes made in the admin panel — shift timings,
  /// approvals, announcements — show up without signing out.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final since = _pausedAt;
      _pausedAt = null;
      unawaited(_phone?.checkNow());
      if (since != null && _app.loaded && DateTime.now().difference(since) >= const Duration(seconds: 10)) {
        unawaited(_app.refresh());
      } else {
        // Short trip away: just pick up new requests for the approval queues.
        unawaited(_app.refreshRequests());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_onDarkModeChanged);
    _writeErrorSub?.cancel();
    _phone?.dispose();
    _reminder.dispose();
    _router.dispose();
    _auth.dispose();
    _app.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthController>.value(value: _auth),
        ChangeNotifierProvider<AppController>.value(value: _app),
      ],
      // MaterialApp is built once. Only the text-size wrapper listens to
      // AuthController (and only to textScale), so signing in or toggling a
      // preference no longer rebuilds the whole app and its theme.
      child: MaterialApp.router(
        title: 'HRM Matainja - Office Management & Attendance',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: _messengerKey,
        theme: _theme,
        // Switch instantly: widgets reading AppColors change in one frame, so
        // an animated Theme would briefly mix light and dark.
        themeAnimationDuration: Duration.zero,
        routerConfig: _router,
        // en_US stays the app's language; en_GB is only for date pickers
        // that want dd/mm/yyyy entry.
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en', 'US'), Locale('en', 'GB')],
        builder: (context, child) => _TextScaleWrapper(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}

/// Applies the in-app text size on top of the phone's accessibility font size
/// instead of replacing it.
class _TextScaleWrapper extends StatelessWidget {
  const _TextScaleWrapper({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final factor = context.select<AuthController, double>((a) => a.textScale);
    final system = MediaQuery.textScalerOf(context);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: _ScaledTextScaler(system, factor)),
      child: child,
    );
  }
}

/// The system text scaler multiplied by the user's in-app text size, capped
/// so very large system fonts don't break layouts entirely.
class _ScaledTextScaler extends TextScaler {
  const _ScaledTextScaler(this.system, this.factor);
  final TextScaler system;
  final double factor;

  static const double _maxScale = 2.0;

  @override
  double scale(double fontSize) {
    final scaled = system.scale(fontSize) * factor;
    final cap = fontSize * _maxScale;
    return scaled > cap ? cap : scaled;
  }

  // ignore: deprecated_member_use
  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is _ScaledTextScaler && other.system == system && other.factor == factor;

  @override
  int get hashCode => Object.hash(system, factor);
}
