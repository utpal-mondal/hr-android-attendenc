import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:office_management/data/api/office_api_client.dart';
import 'package:office_management/data/notify/phone_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serves GET /notifications from [rows].
class _FakeServer implements HttpClientAdapter {
  List<Map<String, dynamic>> rows = [];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final body = jsonEncode({
      'success': true,
      'data': {
        'unread_count': rows.where((r) => r['read_at'] == null).length,
        'notifications': rows,
        'pagination': {'current_page': 1, 'per_page': 20, 'total': rows.length, 'last_page': 1},
      },
    });
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> _row(int id, String type, {bool read = false}) =>
    {'id': id, 'type': type, 'title': 'T$id', 'body': 'B$id', 'read_at': read ? '2026-11-27T10:00:00Z' : null};

void main() {
  late _FakeServer server;
  late OfficeApi api;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _FakeServer();
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = server;
    api = OfficeApi(baseUrl: 'http://test/api/v1', dio: dio, enableLogging: false);
  });

  test('first check only records where the list stands', () async {
    server.rows = [_row(3, 'holiday'), _row(2, 'announcement')];
    expect(await PhoneNotifications.fetchNew(api), isEmpty);
  });

  test('later checks return only newer unread notifications, oldest first', () async {
    server.rows = [_row(3, 'holiday')];
    await PhoneNotifications.fetchNew(api);

    server.rows = [_row(6, 'leave_approved'), _row(5, 'shift', read: true), _row(4, 'holiday'), _row(3, 'holiday')];
    api.clearCache();
    final fresh = await PhoneNotifications.fetchNew(api);
    expect(fresh.map((n) => n.id), [4, 6]);
    expect(fresh.last.type, 'leave_approved');
    expect(fresh.last.title, 'T6');

    api.clearCache();
    expect(await PhoneNotifications.fetchNew(api), isEmpty, reason: 'nothing is shown twice');
  });

  test('an empty list still sets the baseline', () async {
    server.rows = [];
    await PhoneNotifications.fetchNew(api);
    server.rows = [_row(1, 'announcement')];
    api.clearCache();
    expect((await PhoneNotifications.fetchNew(api)).map((n) => n.id), [1]);
  });
}
