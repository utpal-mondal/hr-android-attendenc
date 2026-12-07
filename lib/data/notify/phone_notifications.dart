import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../controllers/app_controller.dart';
import '../../controllers/auth_controller.dart';
import '../../core/notifications/notification_routes.dart';
import '../api/api_config.dart';
import '../api/office_api_client.dart';

/// Phone notifications without Firebase or any other push service.
///
/// The backend stores every notification (GET /notifications). The app checks
/// that list and shows new rows in the phone's notification bar:
/// * **App closed / in the background:** Android WorkManager runs
///   [phoneNotificationsDispatcher] about every 15 minutes (Android's
///   minimum; battery saving can delay it).
/// * **App open:** checked every minute and on return to the app; new ones
///   show as an in-app banner and the lists refresh.
/// * **Tapping** a notification opens the matching screen.
///
/// Needs "Remember me" at login: the background check uses the saved token.
const _channelId = 'officehub_alerts'; // also created in MainActivity.kt
const _channelName = 'Alerts';
const _taskUniqueName = 'officehub.notifications.check';
const _kLastSeenId = 'phone_notifications.last_seen_id';

/// Background entry point, run by WorkManager in its own isolate.
@pragma('vm:entry-point')
void phoneNotificationsDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      await PhoneNotifications.checkInBackground();
    } catch (e) {
      debugPrint('Background notification check failed: $e');
    }
    return true; // never retry: the next periodic run checks again
  });
}

/// One server notification, as much as the phone needs.
class NewNotification {
  const NewNotification(this.id, this.title, this.body, this.type);
  final int id;
  final String title;
  final String body;
  final String type;
}

class PhoneNotifications {
  PhoneNotifications({
    required this.api,
    required this.auth,
    required this.app,
    required this.router,
    required this.onForeground,
  });

  final OfficeApi api;
  final AuthController auth;
  final AppController app;
  final GoRouter router;

  /// In-app banner for notifications that arrive while the app is open;
  /// `open` jumps to the related screen.
  final void Function(String title, String body, VoidCallback open) onForeground;

  static final _plugin = FlutterLocalNotificationsPlugin();

  static bool get supported => !kIsWeb && Platform.isAndroid;

  Timer? _timer;
  bool _wasSignedIn = false;
  String? _pendingType; // tapped before the session was restored
  bool _checking = false;

  // ─────────────────────────────────────────────────────────── shared logic

  static Future<void> _initPlugin({DidReceiveNotificationResponseCallback? onTap}) async {
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_notification')),
      onDidReceiveNotificationResponse: onTap,
    );
  }

  /// Returns server notifications newer than the last one seen on this phone
  /// and remembers the newest. The first check after sign-in only records
  /// where the list stands, so old notifications don't pop up.
  static Future<List<NewNotification>> fetchNew(OfficeApi api) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the other isolate may have moved it on
    final page = await api.listNotifications();
    final all = [
      for (final j in page.items)
        if (int.tryParse('${j['id']}') case final id?)
          (id: id, unread: j['read_at'] == null, j: j),
    ];
    if (all.isEmpty) {
      if (prefs.getInt(_kLastSeenId) == null) await prefs.setInt(_kLastSeenId, 0);
      return const [];
    }
    final newest = all.map((e) => e.id).reduce((a, b) => a > b ? a : b);
    final lastSeen = prefs.getInt(_kLastSeenId);
    if (lastSeen == null || newest > lastSeen) await prefs.setInt(_kLastSeenId, newest);
    if (lastSeen == null) return const [];
    final fresh = all.where((e) => e.id > lastSeen && e.unread).toList()..sort((a, b) => a.id.compareTo(b.id));
    return [
      for (final e in fresh)
        NewNotification(e.id, '${e.j['title'] ?? 'Notification'}', '${e.j['body'] ?? ''}', '${e.j['type'] ?? ''}'),
    ];
  }

  static Future<void> _show(List<NewNotification> items) async {
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        importance: Importance.high,
        priority: Priority.high,
        color: Color(0xFF1F6F66),
        styleInformation: BigTextStyleInformation(''),
      ),
    );
    // A long gap (phone off for a day) can bring many; show the latest few.
    final shown = items.length > 5 ? items.sublist(items.length - 5) : items;
    for (final n in shown) {
      await _plugin.show(id: n.id, title: n.title, body: n.body, notificationDetails: details, payload: n.type);
    }
  }

  /// Runs inside WorkManager while the app is closed.
  static Future<void> checkInBackground() async {
    DartPluginRegistrant.ensureInitialized();
    final api = OfficeApi(baseUrl: ApiConfig.baseUrl, enableLogging: false);
    if (!await api.loadStoredToken()) return; // signed out, or no "Remember me"
    await _initPlugin();
    final fresh = await fetchNew(api);
    if (fresh.isNotEmpty) await _show(fresh);
  }

  // ──────────────────────────────────────────────────────── in the app

  Future<void> start() async {
    if (!supported) return;
    try {
      await _initPlugin(onTap: (r) => _open(r.payload));
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _pendingType = launch!.notificationResponse?.payload ?? '';
      await Workmanager().initialize(phoneNotificationsDispatcher);
    } catch (e) {
      debugPrint('Phone notifications unavailable: $e');
      return;
    }
    auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  void _onAuthChanged() {
    final signedIn = auth.role != null;
    if (signedIn == _wasSignedIn) return;
    _wasSignedIn = signedIn;
    if (signedIn) {
      unawaited(_onSignedIn());
      final pending = _pendingType;
      if (pending != null) {
        _pendingType = null;
        // Let the router finish its redirect to home first.
        Future<void>.delayed(const Duration(milliseconds: 700), () => _open(pending));
      }
    } else {
      unawaited(_onSignedOut());
    }
  }

  Future<void> _onSignedIn() async {
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await Workmanager().registerPeriodicTask(
        _taskUniqueName,
        _taskUniqueName,
        frequency: const Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      );
    } catch (e) {
      debugPrint('Could not schedule the notification check: $e');
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(checkNow()));
    unawaited(checkNow());
  }

  /// Signing out (or a rejected session): stop checking, and let the next
  /// account start from a clean slate on this phone.
  Future<void> _onSignedOut() async {
    _timer?.cancel();
    _timer = null;
    try {
      await Workmanager().cancelByUniqueName(_taskUniqueName);
      await _plugin.cancelAll();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kLastSeenId);
    } catch (_) {}
  }

  /// Checks now while the app is open (also called when it returns to the
  /// front). In the background the WorkManager task does the work instead.
  Future<void> checkNow() async {
    if (!supported || auth.role == null || _checking) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _checking = true;
    try {
      final fresh = await fetchNew(api);
      if (fresh.isEmpty) return;
      unawaited(app.refresh());
      final last = fresh.last;
      final more = fresh.length > 1 ? ' (+${fresh.length - 1} more)' : '';
      onForeground('${last.title}$more', last.body, () => _open(fresh.length > 1 ? null : last.type));
    } catch (e) {
      debugPrint('Notification check failed: $e');
    } finally {
      _checking = false;
    }
  }

  void _open(String? type) {
    final role = auth.role;
    if (role == null) {
      _pendingType = type ?? '';
      return;
    }
    router.go(routeForNotification(role, type));
    unawaited(app.refresh());
  }

  void dispose() {
    _timer?.cancel();
    auth.removeListener(_onAuthChanged);
  }
}
