import 'enums.dart';

class AttendanceBreak {
  AttendanceBreak({required this.start, this.end});
  final DateTime start;
  DateTime? end;

  Duration get duration {
    final d = (end ?? DateTime.now()).difference(start);
    return d.isNegative ? Duration.zero : d;
  }
}

/// GPS fix taken when the employee punches in or out.
class PunchLocation {
  const PunchLocation({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    this.distanceFromOfficeMeters,
    this.officeName,
  });
  final double latitude;
  final double longitude;
  final int accuracyMeters;

  /// Straight-line distance from the employee's branch office, when known.
  final int? distanceFromOfficeMeters;
  final String? officeName;

  /// The demo build sends a 0,0 placeholder instead of a real GPS fix.
  bool get isReal => latitude != 0 || longitude != 0;
}

class AttendanceEvent {
  AttendanceEvent(this.type, this.time);
  final AttendanceEventType type;
  final DateTime time;

  String get label => switch (type) {
        AttendanceEventType.checkIn => 'Checked in',
        AttendanceEventType.breakStart => 'Break started',
        AttendanceEventType.breakEnd => 'Break ended',
        AttendanceEventType.checkOut => 'Checked out',
      };
}

class Attendance {
  Attendance({
    required this.id,
    required this.employeeId,
    required this.date,
    required this.status,
    this.checkIn,
    this.checkOut,
    List<AttendanceBreak>? breaks,
    this.office = 'Kolkata HQ',
    this.note,
  }) : breaks = breaks ?? [];

  final String id;
  final String employeeId;
  final DateTime date;
  AttendanceStatus status;
  DateTime? checkIn;
  DateTime? checkOut;
  final List<AttendanceBreak> breaks;
  String office;
  String? note;

  /// Device location captured for the most recent punch (check-in or
  /// check-out). Sent to the API, which enforces the branch geofence.
  PunchLocation? punchLocation;

  /// Where the employee checked in / out (shown to HR, managers and admins).
  PunchLocation? checkInLocation;
  PunchLocation? checkOutLocation;

  bool get isWfh => status == AttendanceStatus.wfh;

  Duration get breakTime => breaks.fold(Duration.zero, (sum, b) => sum + b.duration);

  /// Longest a session can stay open and still count as "working now". An
  /// older session without a check-out is a missed check-out, not a 30-hour
  /// day (covers night shifts that run past midnight).
  static const maxOpenSession = Duration(hours: 16);

  /// Checked in, not checked out, and still within a working day.
  bool get isOpenSession {
    final start = checkIn;
    return start != null && checkOut == null && DateTime.now().difference(start) < maxOpenSession;
  }

  /// Checked in on an earlier day but never checked out (needs regularization).
  bool get missedCheckOut => checkIn != null && checkOut == null && !isOpenSession;

  Duration get worked {
    final start = checkIn;
    if (start == null) return Duration.zero;
    final end = checkOut ?? (isOpenSession ? DateTime.now() : null);
    if (end == null) return Duration.zero;
    final d = end.difference(start) - breakTime;
    return d.isNegative ? Duration.zero : d;
  }

  Duration get overtime {
    const regular = Duration(hours: 8);
    return worked > regular ? worked - regular : Duration.zero;
  }

  bool get hasWorkData => checkIn != null;

  List<AttendanceEvent> get events {
    final list = <AttendanceEvent>[];
    if (checkIn != null) list.add(AttendanceEvent(AttendanceEventType.checkIn, checkIn!));
    for (final b in breaks) {
      list.add(AttendanceEvent(AttendanceEventType.breakStart, b.start));
      if (b.end != null) list.add(AttendanceEvent(AttendanceEventType.breakEnd, b.end!));
    }
    if (checkOut != null) list.add(AttendanceEvent(AttendanceEventType.checkOut, checkOut!));
    list.sort((a, b) => a.time.compareTo(b.time));
    return list;
  }
}

/// Aggregated numbers used by dashboards and reports.
class AttendanceSummary {
  AttendanceSummary({
    this.present = 0,
    this.late = 0,
    this.wfh = 0,
    this.leave = 0,
    this.halfDay = 0,
    this.absent = 0,
    this.holiday = 0,
    this.avgHours = 0,
    this.overtimeHours = 0,
  });
  int present, late, wfh, leave, halfDay, absent, holiday;
  double avgHours;
  double overtimeHours;

  int get workingDays => present + late + wfh + leave + halfDay + absent;
  int get attended => present + late + wfh + halfDay;
  double get attendancePct => workingDays == 0 ? 0 : attended / workingDays * 100;

  static AttendanceSummary of(Iterable<Attendance> records) {
    final s = AttendanceSummary();
    var minutes = 0;
    var counted = 0;
    var ot = 0;
    for (final a in records) {
      switch (a.status) {
        case AttendanceStatus.present:
          s.present++;
        case AttendanceStatus.late:
          s.late++;
        case AttendanceStatus.wfh:
          s.wfh++;
        case AttendanceStatus.leave:
          s.leave++;
        case AttendanceStatus.halfDay:
          s.halfDay++;
        case AttendanceStatus.absent:
          s.absent++;
        case AttendanceStatus.holiday:
          s.holiday++;
      }
      if (a.checkIn != null && a.checkOut != null) {
        minutes += a.worked.inMinutes;
        ot += a.overtime.inMinutes;
        counted++;
      }
    }
    s.avgHours = counted == 0 ? 0 : minutes / counted / 60;
    s.overtimeHours = ot / 60;
    return s;
  }
}
