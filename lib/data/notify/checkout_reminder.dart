import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../controllers/app_controller.dart';
import '../../controllers/auth_controller.dart';

/// Payload of the reminder; [routeForNotification] opens the punch screen.
const checkOutReminderType = 'checkout_reminder';

/// Minutes offered in Settings for both reminder types.
const checkOutReminderChoices = [10, 20, 30];

/// One reminder notification: when it fires and what it says.
typedef ReminderSlot = ({DateTime at, String title, String body});

/// How long Custom keeps repeating after shift end.
const checkOutReminderRepeatFor = Duration(hours: 2);

/// Most reminders a day can have (Custom 10 min: 1 before + 12 after).
final checkOutReminderMaxSlots = 1 + checkOutReminderRepeatFor.inMinutes ~/ checkOutReminderChoices.first;

/// The reminders for a shift ending at [end] (Settings > Check-out reminder).
/// Checking out cancels the ones still to come.
/// * **Default** ([custom] false): 10 min before shift end, then gaps of
///   20, 30, 10, 20, 30 ... min for up to [checkOutReminderRepeatFor] after
///   shift end. For a 6:00 end: 5:50, 6:10, 6:40, 6:50, 7:10, 7:40, 7:50.
/// * **Custom**: [minutes] (10 / 20 / 30) before shift end, then every
///   [minutes] after shift end for up to [checkOutReminderRepeatFor].
///   For 20 min and a 6:00 end: 5:40, then 6:20, 6:40 ... 8:00.
List<ReminderSlot> checkOutReminderSlots(DateTime end, {required bool custom, required int minutes}) {
  ReminderSlot before(int m) => (
        at: end.subtract(Duration(minutes: m)),
        title: 'Shift ends in $m min',
        body: 'Wrap up and remember to check out in HRM Matainja.',
      );
  ReminderSlot after(int m, {required bool first}) => (
        at: end.add(Duration(minutes: m)),
        title: first ? 'Time to check out' : 'Still checked in',
        body: 'Your shift ended $m min ago. Check out now so your hours are recorded.',
      );

  if (!custom) {
    // 10 min before end, then gaps of 20, 30, 10, 20, 30, 10 ... min.
    const gaps = [20, 30, 10];
    final slots = [before(10)];
    var offset = -10; // minutes from shift end
    for (var i = 0;; i++) {
      offset += gaps[i % gaps.length];
      if (offset > checkOutReminderRepeatFor.inMinutes) break;
      slots.add(after(offset, first: i == 0));
    }
    return slots;
  }
  return [
    before(minutes),
    for (var m = minutes; m <= checkOutReminderRepeatFor.inMinutes; m += minutes) after(m, first: m == minutes),
  ];
}

/// Phone reminder to check out, scheduled on the phone itself (works with
/// the app closed, no server involved).
///
/// While I'm checked in and not checked out ([AppController.checkOutReminderAt]
/// gives my shift end), the slots from [checkOutReminderSlots] are scheduled
/// for the type picked in Settings. Checking out, signing out or turning
/// "Attendance reminders" off cancels them. Android may deliver them a few
/// minutes late (inexact alarms, no exact-alarm permission).
class CheckoutReminder {
  CheckoutReminder({required this.app, required this.auth});

  final AppController app;
  final AuthController auth;

  static final _ids = [for (var i = 0; i < checkOutReminderMaxSlots; i++) 900001 + i];
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// Vibrates for the length of the 3 s sound: 1 s on, short pause, x3.
  static final _vibration = Int64List.fromList([0, 900, 150, 900, 150, 900]);

  static bool get supported => !kIsWeb && Platform.isAndroid;

  String? _scheduledKey; // what the current reminders were set for
  bool _cleared = false;
  bool _permissionAsked = false;
  bool _started = false;

  /// Call after the notification plugin is initialized (PhoneNotifications
  /// does that in API mode; pass [initialize] in mock mode).
  Future<void> start({bool initialize = false}) async {
    if (!supported || _started) return;
    _started = true;
    try {
      if (initialize) {
        await _plugin.initialize(
          settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_notification')),
        );
      }
    } catch (e) {
      debugPrint('Check-out reminder unavailable: $e');
      return;
    }
    app.addListener(_sync);
    auth.addListener(_sync);
    _sync();
  }

  void _sync() {
    final signedIn = auth.role != null;
    final end = signedIn && app.loaded && auth.attendanceReminders ? app.checkOutReminderAt : null;
    if (end == null) {
      // Signed out, reminders off, checked out or not checked in yet.
      if (!_cleared && (!signedIn || app.loaded)) unawaited(_cancel());
      return;
    }
    final custom = auth.checkOutReminderCustom;
    final minutes = checkOutReminderChoices.contains(auth.checkOutReminderMinutes) ? auth.checkOutReminderMinutes : checkOutReminderChoices.first;
    final key = '$end|$custom|$minutes';
    if (key == _scheduledKey) return;
    unawaited(_schedule(key, checkOutReminderSlots(end, custom: custom, minutes: minutes)));
  }

  Future<void> _schedule(String key, List<ReminderSlot> slots) async {
    _scheduledKey = key;
    _cleared = false;
    try {
      if (!_permissionAsked) {
        _permissionAsked = true;
        await _plugin
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          // Own channel: a channel's sound can't change once created, so a
          // new sound needs a new channel id. The plugin creates it.
          'officehub_checkout_alarm',
          'Check-out reminder',
          channelDescription: 'Alarm to check out at the end of your shift',
          importance: Importance.high,
          priority: Priority.high,
          color: const Color(0xFF1F6F66),
          category: AndroidNotificationCategory.alarm,
          // 3 s continuous two-tone alarm (res/raw/checkout_alarm.wav), on
          // the alarm volume so it rings even when notifications are quiet.
          sound: const RawResourceAndroidNotificationSound('checkout_alarm'),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: true,
          vibrationPattern: _vibration,
        ),
      );
      final now = DateTime.now();
      for (var i = 0; i < _ids.length; i++) {
        await _plugin.cancel(id: _ids[i]);
        if (i >= slots.length) continue;
        final s = slots[i];
        if (!s.at.isAfter(now)) continue; // already past: don't pop up late reminders
        await _plugin.zonedSchedule(
          id: _ids[i],
          title: s.title,
          body: s.body,
          scheduledDate: tz.TZDateTime.from(s.at.toUtc(), tz.UTC),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: checkOutReminderType,
        );
      }
    } catch (e) {
      _scheduledKey = null;
      debugPrint('Could not schedule the check-out reminder: $e');
    }
  }

  Future<void> _cancel() async {
    _scheduledKey = null;
    _cleared = true;
    try {
      for (final id in _ids) {
        await _plugin.cancel(id: id);
      }
    } catch (_) {}
  }

  void dispose() {
    app.removeListener(_sync);
    auth.removeListener(_sync);
  }
}
