# Office Management (OfficeHub)

Flutter app for the Office Management API (Laravel 13 + Sanctum, `/api/v1`).
API contract details live in `FLUTTER_API_GUIDE.md` (outside this repo).

## Backend modes (compile-time)

| Mode | Command |
|---|---|
| Real API, physical device via USB (default) | `adb reverse tcp:8080 tcp:8080` then `flutter run` (adb reverse resets on reconnect/reboot) |
| Real API, device over Wi-Fi | `flutter run --dart-define=API_BASE_URL=http://192.168.1.32:8080/office-management-api/public/api/v1` (needs inbound :8080 allowed in Windows Firewall) |
| Real API, Android emulator | `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000/api/v1` |
| Mock demo | `flutter run --dart-define=USE_API=false` |

- Backend runs under Laragon or `php artisan serve` on port 8000. Laragon
  Apache is on port 8080 (vhost `office-management-api.test` →
  `C:/laragon/www/office-management-api/public`); on the emulator use
  `http://10.0.2.2:8080/office-management-api/public/api/v1` since `.test`
  does not resolve there.
- `10.0.2.2` = host localhost from the Android emulator; use LAN IP for real
  devices (`php artisan serve --host=0.0.0.0`).
- Physical device: `adb reverse tcp:8080 tcp:8080` tunnels the API over USB
  (rerun after disconnect/reboot). Dio logs every request/response in debug
  builds via `LogInterceptor` (`OfficeApi(enableLogging: ...)`). Silence
  graphics logcat spam with
  `adb shell setprop log.tag.BLASTBufferQueue S` (+ `BufferQueueConsumer`,
  `SurfaceView`).
- Seed logins (password `password`): `admin@`, `hr@`, `manager@`,
  `employee@example.com`. Login tiles prefill them in API mode.
- See `lib/data/api/api_config.dart`.

## Architecture

- `lib/data/api/office_api_client.dart` — Dio client, one method per endpoint,
  token in `flutter_secure_storage`, `ApiException`, `PagedResult` (handles the
  API's 4 pagination shapes).
- `lib/data/api/api_mappers.dart` — API JSON -> app domain models (date-only
  fields take `substring(0,10)`; instants use `.toLocal()`).
- `lib/data/api/api_app_repository.dart` — `AppRepository` impl. `load()` fetches
  all lists in parallel (role-gated endpoints are guarded). Write hooks do
  **state-diffing**: the UI mutates local objects, and the repo maps each change
  to the right endpoint (punch in/out/break, submit vs approve/reject, etc.).
- `lib/repositories/app_repository.dart` — contract shared by both backends.
- `lib/controllers/` — Provider state (`AppController` data + business rules,
  `AuthController` session). `UserRole` = employee | manager | hr (server
  "Super Admin" and "HR Admin" both map to `hr`).
- Screens never call the API directly; everything goes through `AppController`.

## Super Admin web panel (backend)

- Blade panel inside the Laravel backend at `/admin` (session login, Super
  Admin only; plain CSS in `public/admin-assets/admin.css`, no build step).
  Code: `app/Http/Controllers/Admin/*`, `resources/views/admin/*`,
  `routes/web.php`, tests in `tests/Feature/AdminPanelTest.php`.
- Approvals delegate to the API controllers, so they follow the same rules.
- WFH weekdays are editable there; if changed, update `AppController.wfhWeekday`.

## Attendance & WFH

- Every Wednesday is WFH for everyone, as is any day covered by an approved
  WFH request. On those days the API skips the branch geofence and stores
  status `wfh` (backend setting `attendance.wfh_weekdays`, default `3`; the
  app's `AppController.wfhWeekday` must match).
- GPS is still captured on every punch. Attendance rows carry
  `check_in_location` / `check_out_location` (with distance from the office),
  shown on the attendance board, attendance details and the employee profile's
  Attendance tab (`features/attendance/punch_location_view.dart`).

## Leave / WFH added by HR

- HR / Super Admin add or cancel leave and WFH for an employee from the
  profile's Leave tab (`features/leave/staff_leave_wfh_sheets.dart`,
  `AppController.addLeaveFor` / `addWfhFor` / `cancelLeaveFor` /
  `cancelWfhFor`). Saved as already approved via `POST /staff/{id}/leave`,
  `/staff/{id}/wfh` (+ `/{leaveId|wfhId}/cancel`). Backend:
  `Api\V1\StaffLeaveWfhController`, rules in `LeaveService` / `WfhService`,
  shared with the web panel's "Add leave" / "Add WFH".
- WFH starts today or later; cancelling WFH already under way ends it
  yesterday. Cancelled leave gives the days back.

## Leave / WFH allowances (yearly, per employee)

- HR / Super Admin set each employee's yearly allowance: days per paid
  leave type + WFH days (app: profile > Leave > Set allowance; web panel:
  employee page "Leave & WFH allowance"; API `PUT /staff/{id}/allowances`).
  "Give everyone the default allowance" (`POST /allowances/defaults`) fills
  only missing ones with each type's "Max days / year" + the WFH days given.
- Nothing is allowed until set (0 days). Unpaid types (Loss of Pay) have no
  limit. Leave allowance = `leave_balances.opening + accrued`; WFH =
  `wfh_allowances.days`. WFH days counted = Mon-Fri minus the company WFH
  weekday; pending and approved both use the allowance.
- Backend: `AllowanceService` (summaries, `ensureLeaveAvailable` /
  `ensureWfhAvailable`), enforced on employee requests and on HR's
  add-leave / add-WFH. `GET /leave/balances` returns every type with
  `entitled` / `limited` / `available`; `GET /wfh/balance`.
- App: `AppController.balancesFor` / `wfhBalanceFor` (server numbers; local
  only in mock mode), `leaveBlockedReason` / `wfhBlockedReason`. At 0 left
  the Apply / Request buttons only show a message (`openApplyLeave`,
  `openApplyWfh` in `features/leave/allowance_widgets.dart`).
- Leave is counted in working days: Mon - Fri that are not holidays
  (server `LeaveService::workingDays` / `holidayDates`, company-wide or the
  staff's branch; app `AppController.leaveDaysBetween`,
  `RequestDates.workingDaysExcept`, `LeaveRequest.totalDays` from the
  server). WFH = the same minus the company WFH weekday
  (`AllowanceService::wfhDays`, `AppController.wfhCountedDays`).

## Holidays

- HR / Super Admin add them (app `/admin/holidays`, web panel incl. CSV
  import). Everyone sees them: `/employee/holidays`, `/manager/holidays`
  (`HolidaysScreen(manage: false)`), "Upcoming holidays" on the Leave and
  WFH screens, the company calendar.
- Never taken from leave or WFH. A holiday with no punch shows as
  `AttendanceStatus.holiday`, not absent (`AppController.statusOn`,
  attendance board); payroll already pays them.

## Regularization (attendance corrections)

- Approving a correction re-evaluates the day like a punch, both server-side
  (`AttendanceService::applyCorrection`: shift, wfh/late/present, late /
  worked / overtime minutes) and locally (`AppController.punchStatus`). Keep
  the two rules in sync. One pending request per staff per date.
- A past record with no check-out is a missed check-out
  (`Attendance.missedCheckOut`), worked = 0; only a session open < 16 h
  counts live.

## Shifts

- A person's shift comes from their dated shift assignment. `GET /staff`
  and `/staff/{id}` embed today's shift as `shift` (backend
  `Staff::currentShiftAssignment`); `/attendance/today` has the user's own.
- `AppController.shiftOf` matches by name; anyone unassigned gets the
  shift most employees are on. Never pick `shifts.first` (`/shifts` is
  ordered newest first) or a hard-coded time.

## Helpdesk routing

- The ticket category decides who handles it: "Manager" -> the raiser's
  reporting manager (HR if they have none), "Super Admin" -> Super Admins
  only, anything else ("HR", "IT Support", ...) -> HR Admins + Super Admin.
  Super Admin sees every ticket. Backend: `Ticket::audienceFor`,
  `scopeVisibleTo`, `isHandledBy`, `handlerIds` (also used for notifications);
  app: `AppController.ticketAudienceOf`. Keep the two in sync.
- Manager / HR / Admin get `/manager/helpdesk`, `/admin/helpdesk`
  (`HelpdeskScreen(manage: true)`): Inbox (reply, start, ask employee,
  resolve, close) + My tickets. A support reply moves Open -> In Progress;
  the raiser replying moves Waiting on you -> In Progress; the raiser can
  close a resolved ticket.

## Phone notifications (no Firebase / push service)

- Backend: `app/Services/NotificationEvents.php` (model events: who is told
  about what, for API and web panel alike) and `NotificationService`
  (creates `notifications` rows, never notifies the actor; muted in
  console/seeders and via `NotificationService::muted`).
- App: `lib/data/notify/phone_notifications.dart` polls `GET /notifications`
  and shows rows newer than the last seen id (SharedPreferences) with
  `flutter_local_notifications`. Closed app: WorkManager task every 15 min
  (Android minimum; Doze / MIUI battery saver can delay it). Open app:
  every minute + on resume, shown as an in-app banner. First check after
  sign-in only sets the baseline. Background needs "Remember me" (saved
  token). Taps open `routeForNotification`
  (`lib/core/notifications/notification_routes.dart`).
- Check-out reminder (`lib/data/notify/checkout_reminder.dart`): scheduled
  on the phone (no server) while checked in without a check-out
  (`AppController.checkOutReminderAt` = shift end). Settings > Check-out
  reminder (`AuthController.attendanceReminders` on/off,
  `checkOutReminderCustom`, `checkOutReminderMinutes`): Default = 10 min
  before shift end, then gaps of 20, 30, 10, 20, 30 ... min for up to 2 h
  (6:00 end -> 5:50, 6:10, 6:40, 6:50, 7:10, 7:40, 7:50); Custom N (10 / 20 / 30) = N min before shift end,
  then every N min after it for up to 2 h (`checkOutReminderSlots`). Rings on
  its own channel `officehub_checkout_alarm` (alarm volume, 3 s two-tone
  `res/raw/checkout_alarm.wav`, kept in release by `res/raw/keep.xml`, plus
  3 s vibration). A channel's sound is fixed once created: to change the
  sound, rename the file and use a new channel id. Cancelled on check-out / sign-out / off. Inexact alarms (no exact-alarm
  permission), so it can arrive a few minutes late; the
  `ScheduledNotification*Receiver`s in the manifest restore it after a
  reboot. Works in mock mode too.
- Android channel `officehub_alerts` is created in `MainActivity.kt`;
  status-bar icon `res/drawable/ic_stat_notification.xml`. Core library
  desugaring is on for flutter_local_notifications (needs AGP >= 8.6).

## Dark mode

- Settings > Dark mode for every role (`SettingsScreen` Preferences,
  `AdminSettingsScreen` Appearance); light by default; saved on the phone
  (`AuthController.darkMode`, key `pref.darkMode`, read in `main.dart`
  before the first frame).
- `AppColors` tokens are **getters** with a light and a dark value
  (`AppColors.isDark`), so never use them inside `const` widgets or as
  default parameter values (use `Color? x` + `x ?? AppColors.y`). Use
  `AppColors.card` / `background` / `surfaceMuted` / `muted` instead of
  `Colors.white` or grey hex values for surfaces; white is fine as text on
  coloured buttons. `AppColors.navy` is white in dark mode: text / icons on
  a navy background use `AppColors.onNavy` (never `Colors.white`);
  snackbars use `AppColors.snackBar`.
- Switching rebuilds every element in place (`_onDarkModeChanged` in
  `app.dart`), keeping the current screen and its state;
  `AppTheme.current()` builds the theme for the current mode.

## Known gaps vs the API

- No payslip endpoint → payslips list is always empty in API mode.
- Document upload needs a file path the UI doesn't collect → `addDocument`
  stays local-only; delete works.
- No "unpublish announcement" endpoint → local toggle only.
- Leave/WFH statuses `withdrawn`/`cancelled` collapse to `rejected` (the app
  enum has only pending/approved/rejected); original text kept in
  `reviewerNote`.

## Asset photos & permissions

- Add asset takes a photo with the in-app camera
  (`features/assets/camera_capture_screen.dart`, `camera` package) — the
  system camera app (image_picker) crashes after capture on Xiaomi/MIUI and
  returns nothing; image_picker is only the fallback. Gallery uses
  `image_picker`.
  `lib/core/utils/media_permission.dart` explains, asks for the permission,
  and offers "Open Settings" when it is blocked.
- Android: `CAMERA` is declared (camera not required to install). The gallery
  uses the system photo picker, so no media permission (READ_MEDIA_* stay
  removed for Play policy).
- iOS: `NSCameraUsageDescription` / `NSPhotoLibraryUsageDescription` are in
  `Info.plist`. When an `ios/Podfile` exists, `permission_handler` needs
  `PERMISSION_CAMERA=1`, `PERMISSION_PHOTOS=1` (and `PERMISSION_LOCATION=1`)
  in `GCC_PREPROCESSOR_DEFINITIONS` in `post_install`, or it reports them
  as denied.

## Verify

- `dart analyze lib` and `flutter test` must stay clean.
- Release builds are HTTPS-only (`usesCleartextTraffic="false"` in the main
  AndroidManifest). Plain HTTP for the local dev server is enabled only in
  `android/app/src/debug/AndroidManifest.xml`.

## Play Store release

- Bump `version:` in `pubspec.yaml` (the `+N` build number must be higher than
  the last upload), then `flutter build appbundle --release` and upload
  `build/app/outputs/bundle/release/app-release.aab`.
- Signed with the upload key from `android/key.properties` (git-ignored).
- To share an APK directly (outside Play), run
  `.\tool\build_release_apk.ps1` (bumps `+N`, builds a release APK, copies
  it to `build/hrm_matainja_<version>.apk`; ~16.5 MB: arm64 + armeabi-v7a
  only, native libs compressed via `useLegacyPackaging`, x86 excluded from
  release in `build.gradle.kts`, Dart symbols in `build/symbols/<version>`;
  Android 7.0 / API 24+). It installs as an update without uninstalling only
  if signed with the same release key and `+N` is not lower than the
  installed one. A copy installed from Play is signed by Google's app signing
  key, so a sideloaded APK can't update it (and vice versa). Never share `app-debug.apk` from
  `flutter run`: it only has `libflutter.so` for the connected device's ABI,
  so it fails to install or crashes on 32-bit phones (common on Android 9).
- Launcher icon: adaptive vector in `res/drawable/ic_launcher_foreground.xml`
  + PNGs; Play listing icon in `store/play_store_icon_512.png`.
- Payslips are demo-only and hidden in the live app
  (`NavConfig.demoOnlyPaths`, employee home quick actions).
- QR attendance is switched off everywhere (`FeatureFlags.qrAttendance` in
  `lib/core/feature_flags.dart`): entry points hidden, route redirects to
  the Attendance tab. Flip the flag to bring it back.
