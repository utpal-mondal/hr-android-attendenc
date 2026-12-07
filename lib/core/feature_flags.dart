/// Compile-time switches for features that exist in code but are not in use.
abstract final class FeatureFlags {
  /// QR check-in / check-out. Turned off everywhere (demo and live): every
  /// entry point is hidden and its route redirects to the Attendance tab.
  /// Set to true to bring it back.
  static const qrAttendance = false;
}
