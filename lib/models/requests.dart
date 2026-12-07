import 'enums.dart';

class LeaveRequest {
  LeaveRequest({
    required this.id,
    required this.employeeId,
    required this.type,
    required this.from,
    required this.to,
    this.halfDay = false,
    required this.reason,
    this.status = RequestStatus.pending,
    required this.appliedOn,
    this.hasAttachment = false,
    this.reviewerNote,
    this.totalDays,
  });

  final String id;
  final String employeeId;
  final String type;
  final DateTime from;
  final DateTime to;
  final bool halfDay;
  final String reason;
  RequestStatus status;
  final DateTime appliedOn;
  final bool hasAttachment;
  String? reviewerNote;

  /// Days taken from the balance as stored by the server (weekends and
  /// holidays already left out). Null for requests made only on the phone.
  final double? totalDays;

  /// Days taken from the balance: the server's count when known, otherwise
  /// Mon - Fri from [from] to [to] (0.5 for a half day). Holidays are left
  /// out by `AppController.leaveDaysBetween` when it creates a request.
  double get days {
    if (totalDays != null) return totalDays!;
    if (halfDay) return 0.5;
    var n = 0;
    for (var d = DateTime(from.year, from.month, from.day); !d.isAfter(DateTime(to.year, to.month, to.day)); d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday < DateTime.saturday) n++;
    }
    return n.toDouble();
  }
}

/// What is left of a yearly allowance (one leave type, or work from home).
/// [total] is the allowance HR / Super Admin set for the employee.
class LeaveBalance {
  LeaveBalance({required this.type, required this.total, required this.used, required this.pending, this.limited = true});
  final String type;
  final double total;
  final double used;
  final double pending;

  /// False for unpaid leave (Loss of Pay), which has no allowance.
  final bool limited;

  /// Days still available; never below zero.
  double get remaining {
    final left = total - used - pending;
    return left < 0 ? 0 : left;
  }

  /// Nothing left to apply for.
  bool get exhausted => limited && remaining <= 0;
}

class WFHRequest {
  WFHRequest({
    required this.id,
    required this.employeeId,
    required this.from,
    required this.to,
    required this.reason,
    this.status = RequestStatus.pending,
    required this.appliedOn,
  });

  final String id;
  final String employeeId;
  final DateTime from;
  final DateTime to;
  final String reason;
  RequestStatus status;
  final DateTime appliedOn;

  int get days {
    var count = 0;
    var d = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    while (!d.isAfter(end)) {
      if (d.weekday < 6) count++;
      d = DateTime(d.year, d.month, d.day + 1);
    }
    return count == 0 ? 1 : count;
  }
}

class RegularizationRequest {
  RegularizationRequest({
    required this.id,
    required this.employeeId,
    required this.date,
    this.requestedIn,
    this.requestedOut,
    required this.reason,
    this.status = RequestStatus.pending,
    required this.appliedOn,
    this.hasAttachment = false,
  }) : assert(requestedIn != null || requestedOut != null, 'Correct at least one time');

  final String id;
  final String employeeId;
  final DateTime date;

  /// Corrected check-in; null = keep the recorded check-in.
  final DateTime? requestedIn;

  /// Corrected check-out; null = keep the recorded check-out.
  final DateTime? requestedOut;
  final String reason;
  RequestStatus status;
  final DateTime appliedOn;
  final bool hasAttachment;

  /// What is being corrected, e.g. "Check-in 09:30", "Check-out 18:30" or
  /// "09:30 - 18:30".
  String describe(String Function(DateTime) time) {
    final i = requestedIn, o = requestedOut;
    if (i != null && o != null) return '${time(i)} - ${time(o)}';
    if (i != null) return 'Check-in ${time(i)}';
    return 'Check-out ${time(o!)}';
  }
}

/// Unified view over leave / WFH / regularization requests for approval screens.
class ApprovalItem {
  ApprovalItem({
    required this.id,
    required this.kind,
    required this.employeeId,
    required this.title,
    required this.detail,
    required this.reason,
    required this.status,
    required this.appliedOn,
  });

  final String id;
  final ApprovalKind kind;
  final String employeeId;
  final String title;
  final String detail;
  final String reason;
  final RequestStatus status;
  final DateTime appliedOn;
}
