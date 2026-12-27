import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_service.dart';
import 'sync_ops.dart';

/// HTTP client for the existing `liquidtt` sync endpoints:
/// `/api/sync/matters`, `/api/sync/ops`, `/api/sync/stream-ticket`,
/// `/api/sync/presence`, and `/api/sync/files/:sha`.
class SyncApi {
  SyncApi._();

  static Map<String, String> _headers() {
    final token = ApiService.token;
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  static Future<Map<String, dynamic>> pushOps({
    required String matterId,
    required List<SyncOp> ops,
  }) async {
    final resp = await http.post(
      Uri.parse('${ApiService.baseUrl}/api/sync/ops'),
      headers: _headers(),
      body: jsonEncode({
        'matterId': matterId,
        'ops': ops.map((o) => o.toJson()).toList(),
      }),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException(
        'Sync push failed (${resp.statusCode})',
        status: resp.statusCode,
      );
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  static Future<({List<SyncOp> ops, int lastSeq})> pullOps({
    required String matterId,
    required int sinceSeq,
  }) async {
    final uri = Uri.parse(
      '${ApiService.baseUrl}/api/sync/ops?matterId=${Uri.encodeQueryComponent(matterId)}&since=$sinceSeq',
    );
    final resp = await http.get(uri, headers: _headers());
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException(
        'Sync pull failed (${resp.statusCode})',
        status: resp.statusCode,
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final rawOps = (data['ops'] as List?) ?? const [];
    final ops = rawOps
        .whereType<Map>()
        .map((m) => SyncOp.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    final lastSeq = (data['lastSeq'] as num?)?.toInt() ?? sinceSeq;
    return (ops: ops, lastSeq: lastSeq);
  }

  static Future<String> fetchStreamTicket(String matterId) async {
    final resp = await http.post(
      Uri.parse('${ApiService.baseUrl}/api/sync/stream-ticket'),
      headers: _headers(),
      body: jsonEncode({'matterId': matterId}),
    );
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw ApiException(
        'Stream ticket failed (${resp.statusCode})',
        status: resp.statusCode,
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return data['ticket'] as String? ?? '';
  }

  static Future<void> postPresence({
    required String matterId,
    String? selectedCardId,
    int? activePage,
  }) async {
    await http.post(
      Uri.parse('${ApiService.baseUrl}/api/sync/presence'),
      headers: _headers(),
      body: jsonEncode({
        'matterId': matterId,
        'selectedCardId': selectedCardId,
        'activePage': activePage,
      }),
    );
  }
}
