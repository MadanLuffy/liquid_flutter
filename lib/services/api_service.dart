import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'storage_service.dart';

/// A failure returned by the Briefly API, or a connection failure when
/// [status] is 0.
class ApiException implements Exception {
  final String message;
  final int status;

  const ApiException(this.message, {this.status = 0});

  /// True when the request never reached the server.
  bool get unreachable => status == 0;

  @override
  String toString() => message;
}

class ApiUser {
  final String id;
  final String email;

  const ApiUser({required this.id, required this.email});

  factory ApiUser.fromJson(Map<String, dynamic> json) => ApiUser(
    id: json['id'] as String? ?? '',
    email: json['email'] as String? ?? '',
  );

  Map<String, dynamic> toJson() => {'id': id, 'email': email};
}

class ApiSession {
  final String token;
  final ApiUser user;

  const ApiSession({required this.token, required this.user});
}

class ApiContact {
  final String id;
  final String email;

  const ApiContact({required this.id, required this.email});

  factory ApiContact.fromJson(Map<String, dynamic> json) => ApiContact(
    id: json['id'] as String? ?? '',
    email: json['email'] as String? ?? '',
  );
}

class ApiPendingShare {
  final String id;
  final String matterName;
  final String fromEmail;
  final int sharedAt;
  final int? openedAt;

  const ApiPendingShare({
    required this.id,
    required this.matterName,
    required this.fromEmail,
    required this.sharedAt,
    this.openedAt,
  });
}

class ApiSentShare {
  final String id;
  final String matterName;
  final String toEmail;
  final int sharedAt;
  final int? openedAt;

  const ApiSentShare({
    required this.id,
    required this.matterName,
    required this.toEmail,
    required this.sharedAt,
    this.openedAt,
  });
}

class ApiAiPassage {
  final String label;
  final String text;
  final String? docId;
  final int? page;

  const ApiAiPassage({
    required this.label,
    required this.text,
    this.docId,
    this.page,
  });

  Map<String, dynamic> toJson() => {'label': label, 'text': text};
}

class ApiHealth {
  final bool ok;
  final String driver;
  final String database;

  const ApiHealth({
    required this.ok,
    required this.driver,
    required this.database,
  });
}

class FetchPageResult {
  final Uint8List bytes;
  final String contentType;
  final String finalUrl;

  const FetchPageResult({
    required this.bytes,
    required this.contentType,
    required this.finalUrl,
  });
}

/// Client for the Briefly Express API in `liquidtt/server`.
///
/// The API owns accounts, contacts, sharing and AI answers. Matters, PDFs and
/// notes stay in the local Hive store, exactly like the React app keeps its
/// work product in IndexedDB while the server handles identity and sharing.
class ApiService {
  ApiService._();

  static const String _tokenKey = 'api_token_v1';

  /// Override for a remote server: `--dart-define=BRIEFLY_API_URL=https://your-api.example.com`
  static const String _configuredUrl = String.fromEnvironment(
    'BRIEFLY_API_URL',
  );

  static String? _token;

  static String get baseUrl {
    final custom = _configuredUrl.trim();
    if (custom.isNotEmpty) return custom.replaceAll(RegExp(r'/+$'), '');
    if (kIsWeb) {
      final host = Uri.base.host;
      // Always talk to the local API from a local app build; this also avoids
      // the IPv6 `localhost` mismatch some Windows setups hit.
      if (host.isEmpty ||
          host == 'localhost' ||
          host == '127.0.0.1' ||
          host == '::1') {
        return 'http://127.0.0.1:3002';
      }
      // On HTTPS deployments without BRIEFLY_API_URL, default to the live
      // Render API service so login, sharing, AI, and sync work out of the box.
      if (Uri.base.scheme == 'https') {
        return 'https://briefly-prcq.onrender.com';
      }
      return 'http://$host:3002';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      // The Android emulator reaches the host machine through 10.0.2.2.
      // On a physical Android/iOS device pass
      // --dart-define=BRIEFLY_API_URL=http://<computer-lan-ip>:3002
      return 'http://10.0.2.2:3002';
    }
    return 'http://127.0.0.1:3002';
  }

  static bool get hasToken => (_token?.isNotEmpty ?? false);

  static String? get token => _token;

  /// The account named by the stored JWT, usable while the server is busy.
  static ApiUser? get tokenUser {
    final raw = _token;
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split('.');
    if (parts.length < 2) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is! Map) return null;
      final exp = payload['exp'];
      if (exp is num && exp * 1000 < DateTime.now().millisecondsSinceEpoch)
        return null;
      final sub = payload['sub'];
      final email = payload['email'];
      if (sub is! String || email is! String) return null;
      return ApiUser(id: sub, email: email);
    } catch (_) {
      return null;
    }
  }

  static Future<void> init() async {
    if (_token != null) return;
    final stored = StorageService.instance.getString(_tokenKey);
    if (stored != null && stored.isNotEmpty) _token = stored;
  }

  static Future<void> _saveToken(String? value) async {
    _token = value;
    if (value == null || value.isEmpty) {
      await StorageService.instance.remove(_tokenKey);
    } else {
      await StorageService.instance.setString(_tokenKey, value);
    }
  }

  static Map<String, String> _headers({bool json = false}) => {
    if (json) 'Content-Type': 'application/json',
    if (hasToken) 'Authorization': 'Bearer $_token',
  };

  static Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    try {
      return await request().timeout(timeout);
    } on TimeoutException {
      throw const ApiException(
        'The Briefly server took too long to respond.',
        status: 0,
      );
    } catch (_) {
      throw ApiException(
        'The Briefly server could not be reached at $baseUrl. Start it with `npm run dev:api` in liquidtt.',
        status: 0,
      );
    }
  }

  static Map<String, dynamic> _json(http.Response res) {
    if (res.body.isEmpty) return {};
    try {
      final decoded = jsonDecode(res.body);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } catch (_) {
      return {};
    }
  }

  static dynamic _decodeBody(http.Response res) {
    if (res.body.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static ApiException _error(http.Response res) {
    final data = _decodeBody(res);
    final message = data is Map && data['error'] is String
        ? data['error'] as String
        : 'The Briefly server returned ${res.statusCode}.';
    return ApiException(message, status: res.statusCode);
  }

  static int _millis(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) {
      final raw = value.trim();
      final parsed = DateTime.tryParse(raw);
      if (parsed == null) return 0;
      // SQLite stores `datetime('now')` as UTC without a zone suffix. Parsing
      // it as local time would make a share look hours old, so add the zone.
      final hasZone = RegExp(
        r'(Z|[+-]\d{2}:?\d{2})$',
        caseSensitive: false,
      ).hasMatch(raw);
      if (hasZone || !parsed.isUtc) {
        if (!hasZone) {
          return DateTime.utc(
            parsed.year,
            parsed.month,
            parsed.day,
            parsed.hour,
            parsed.minute,
            parsed.second,
            parsed.millisecond,
            parsed.microsecond,
          ).millisecondsSinceEpoch;
        }
        return parsed.millisecondsSinceEpoch;
      }
      return parsed.millisecondsSinceEpoch;
    }
    return 0;
  }

  // ---------------------------------------------------------------------------
  // Health
  // ---------------------------------------------------------------------------

  static Future<ApiHealth> health() async {
    final res = await _send(
      () => http.get(Uri.parse('$baseUrl/api/health')),
      timeout: const Duration(seconds: 4),
    );
    if (res.statusCode != 200) throw _error(res);
    final data = _json(res);
    return ApiHealth(
      ok: data['ok'] == true,
      driver: data['driver'] as String? ?? 'unknown',
      database: data['database'] as String? ?? 'unknown',
    );
  }

  static Future<bool> isReachable() async {
    try {
      final h = await health();
      return h.ok;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Auth
  // ---------------------------------------------------------------------------

  static Future<ApiSession> login(String email, String password) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/auth/login'),
        headers: _headers(json: true),
        body: jsonEncode({
          'email': email.trim().toLowerCase(),
          'password': password,
        }),
      ),
      timeout: const Duration(seconds: 12),
    );
    if (res.statusCode != 200) throw _error(res);
    final data = _json(res);
    final token = data['token'] as String? ?? '';
    final user = data['user'] is Map
        ? ApiUser.fromJson(Map<String, dynamic>.from(data['user'] as Map))
        : null;
    if (token.isEmpty || user == null) {
      throw const ApiException('The server returned an incomplete session.');
    }
    await _saveToken(token);
    return ApiSession(token: token, user: user);
  }

  static Future<ApiSession> register(String email, String password) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/auth/register'),
        headers: _headers(json: true),
        body: jsonEncode({
          'email': email.trim().toLowerCase(),
          'password': password,
        }),
      ),
      timeout: const Duration(seconds: 15),
    );
    if (res.statusCode != 200) throw _error(res);
    final data = _json(res);
    final token = data['token'] as String? ?? '';
    final user = data['user'] is Map
        ? ApiUser.fromJson(Map<String, dynamic>.from(data['user'] as Map))
        : null;
    if (token.isEmpty || user == null) {
      throw const ApiException('The server returned an incomplete session.');
    }
    await _saveToken(token);
    return ApiSession(token: token, user: user);
  }

  static Future<ApiUser?> me() async {
    if (!hasToken) return null;
    final res = await _send(
      () => http.get(Uri.parse('$baseUrl/api/auth/me'), headers: _headers()),
      timeout: const Duration(seconds: 8),
    );
    if (res.statusCode == 401) {
      await _saveToken(null);
      return null;
    }
    if (res.statusCode != 200) throw _error(res);
    final data = _json(res);
    final user = data['user'];
    if (user is! Map) return null;
    return ApiUser.fromJson(Map<String, dynamic>.from(user));
  }

  static Future<void> logout() => _saveToken(null);

  static Future<bool> lookupEmail(String email) async {
    final res = await _send(
      () => http.get(
        Uri.parse(
          '$baseUrl/api/auth/lookup?email=${Uri.encodeQueryComponent(email.trim().toLowerCase())}',
        ),
        headers: _headers(),
      ),
    );
    if (res.statusCode != 200) throw _error(res);
    return _json(res)['exists'] == true;
  }

  // ---------------------------------------------------------------------------
  // Contacts
  // ---------------------------------------------------------------------------

  static Future<List<ApiContact>> contacts() async {
    final res = await _send(
      () => http.get(Uri.parse('$baseUrl/api/contacts'), headers: _headers()),
    );
    if (res.statusCode != 200) throw _error(res);
    final list = _json(res)['contacts'];
    return (list is List ? list : const [])
        .whereType<Map>()
        .map((e) => ApiContact.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  static Future<void> addContact(String email) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/contacts'),
        headers: _headers(json: true),
        body: jsonEncode({'email': email.trim().toLowerCase()}),
      ),
    );
    if (res.statusCode != 200) throw _error(res);
  }

  static Future<void> removeContact(String email) async {
    final res = await _send(
      () => http.delete(
        Uri.parse(
          '$baseUrl/api/contacts?email=${Uri.encodeQueryComponent(email.trim().toLowerCase())}',
        ),
        headers: _headers(),
      ),
    );
    if (res.statusCode != 200) throw _error(res);
  }

  // ---------------------------------------------------------------------------
  // Sharing
  // ---------------------------------------------------------------------------

  static Future<List<ApiPendingShare>> pendingShares() async {
    final res = await _send(
      () => http.get(
        Uri.parse('$baseUrl/api/shares/pending'),
        headers: _headers(),
      ),
    );
    if (res.statusCode != 200) throw _error(res);
    final list = _json(res)['shares'];
    return (list is List ? list : const [])
        .whereType<Map>()
        .map((raw) {
          final map = Map<String, dynamic>.from(raw);
          final opened = map['openedAt'];
          return ApiPendingShare(
            id: map['id'] as String? ?? '',
            matterName: map['matterName'] as String? ?? 'Matter',
            fromEmail: map['fromEmail'] as String? ?? '',
            sharedAt: _millis(map['createdAt']),
            openedAt: opened == null ? null : _millis(opened),
          );
        })
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  static Future<List<ApiSentShare>> sentShares() async {
    final res = await _send(
      () =>
          http.get(Uri.parse('$baseUrl/api/shares/sent'), headers: _headers()),
    );
    if (res.statusCode != 200) throw _error(res);
    final list = _json(res)['shares'];
    return (list is List ? list : const [])
        .whereType<Map>()
        .map((raw) {
          final map = Map<String, dynamic>.from(raw);
          final opened = map['openedAt'];
          return ApiSentShare(
            id: map['id'] as String? ?? '',
            matterName: map['matterName'] as String? ?? 'Matter',
            toEmail: map['toEmail'] as String? ?? '',
            sharedAt: _millis(map['createdAt']),
            openedAt: opened == null ? null : _millis(opened),
          );
        })
        .where((s) => s.id.isNotEmpty)
        .toList();
  }

  static Future<String?> uploadShare({
    required String toEmail,
    required String matterName,
    required String packageJson,
  }) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/shares'),
        headers: _headers(json: true),
        body: jsonEncode({
          'toEmail': toEmail.trim().toLowerCase(),
          'matterName': matterName,
          'packageJson': packageJson,
        }),
      ),
      timeout: const Duration(seconds: 120),
    );
    if (res.statusCode != 200) throw _error(res);
    return _json(res)['id'] as String?;
  }

  static Future<String> downloadShare(String id) async {
    final res = await _send(
      () => http.get(
        Uri.parse('$baseUrl/api/shares/${Uri.encodeComponent(id)}'),
        headers: _headers(),
      ),
      timeout: const Duration(seconds: 120),
    );
    if (res.statusCode != 200) throw _error(res);
    return utf8.decode(res.bodyBytes);
  }

  static Future<void> markShareOpened(String id) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/shares/${Uri.encodeComponent(id)}/opened'),
        headers: _headers(),
      ),
      timeout: const Duration(seconds: 10),
    );
    if (res.statusCode != 200) throw _error(res);
  }

  // ---------------------------------------------------------------------------
  // AI
  // ---------------------------------------------------------------------------

  static Future<bool> aiEnabled() async {
    if (!hasToken) return false;
    try {
      final res = await _send(
        () =>
            http.get(Uri.parse('$baseUrl/api/ai/status'), headers: _headers()),
        timeout: const Duration(seconds: 5),
      );
      if (res.statusCode != 200) return false;
      return _json(res)['enabled'] == true;
    } catch (_) {
      return false;
    }
  }

  static Future<String> aiChat({
    required String question,
    required String mode,
    required String matterName,
    required String client,
    required List<ApiAiPassage> passages,
  }) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/ai/chat'),
        headers: _headers(json: true),
        body: jsonEncode({
          'question': question,
          'mode': mode,
          'matterName': matterName,
          'client': client,
          'passages': passages.map((p) => p.toJson()).toList(),
        }),
      ),
      timeout: const Duration(seconds: 40),
    );
    if (res.statusCode != 200) throw _error(res);
    final text = _json(res)['text'] as String? ?? '';
    if (text.trim().isEmpty)
      throw const ApiException('The AI service returned an empty answer.');
    return text.trim();
  }

  // ---------------------------------------------------------------------------
  // Page fetching
  // ---------------------------------------------------------------------------

  static Future<FetchPageResult> fetchPage(String url) async {
    final res = await _send(
      () => http.post(
        Uri.parse('$baseUrl/api/fetch-page'),
        headers: _headers(json: true),
        body: jsonEncode({'url': url}),
      ),
      timeout: const Duration(seconds: 25),
    );
    if (res.statusCode != 200) throw _error(res);
    final encoded = res.headers['x-final-url'] ?? '';
    String finalUrl = url;
    if (encoded.isNotEmpty) {
      try {
        finalUrl = Uri.decodeFull(encoded);
      } catch (_) {
        finalUrl = encoded;
      }
    }
    return FetchPageResult(
      bytes: res.bodyBytes,
      contentType: res.headers['content-type'] ?? 'text/html',
      finalUrl: finalUrl,
    );
  }
}
