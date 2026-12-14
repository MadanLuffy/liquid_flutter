import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import 'api_service.dart';
import 'storage_service.dart';

/// Accounts and sessions, backed by the Briefly Express API.
///
/// The API (in `liquidtt/server`) stores users, contacts and shares in SQLite.
/// A JWT is kept locally so a reload stays signed in; guest mode is local-only.
class AuthService extends ChangeNotifier {
  AuthService._();

  static final AuthService instance = AuthService._();

  static const String _sessionKey = 'auth_session';
  static const String _nameKeyPrefix = 'profile_name_';

  /// Demo account seeded by `liquidtt/scripts/seed-mysql-user.mjs`.
  static const String demoEmail = 'demo@liquidtt.local';
  static const String demoPassword = 'liquidtt123';

  AppUser? _user;
  bool _guest = false;
  bool _ready = false;
  String? _startupNotice;

  bool get ready => _ready;
  AppUser? get user => _user;
  bool get guestMode => _guest;
  bool get signedIn => _user != null;
  List<AppUser> get users => _user == null ? const [] : [_user!];

  /// A non-fatal message from the last startup attempt (for example the API was
  /// unreachable but a stored session is still trusted).
  String? get startupNotice => _startupNotice;

  /// Whether the app can use server features (sharing, contacts, AI).
  bool get online => _user != null && ApiService.hasToken;

  /// Data-ownership key: the signed-in e-mail, or `guest` in demo mode.
  String get ownerKey => _user?.email ?? 'guest';

  String get displayName {
    final current = _user;
    if (current == null) return 'Guest';
    if (current.name.trim().isNotEmpty) return current.name.trim();
    return current.email.split('@').first;
  }

  Future<void> init() async {
    if (_ready) return;
    await ApiService.init();

    final session = StorageService.instance.getString(_sessionKey);
    if (session == 'guest') {
      _guest = true;
    }

    if (ApiService.hasToken) {
      ApiUser? remote;
      try {
        remote = await ApiService.me();
      } on ApiException catch (e) {
        if (!e.unreachable) remote = null;
      } catch (_) {
        remote = null;
      }
      final user = remote ?? (ApiService.hasToken ? ApiService.tokenUser : null);
      if (user != null && user.email.isNotEmpty) {
        _user = _userFor(user.email);
        _guest = false;
        await StorageService.instance.setString(_sessionKey, user.email);
        if (remote == null) {
          _startupNotice = 'Signed in from a saved session. Start the Briefly API to sync sharing.';
        }
      } else {
        await ApiService.logout();
        if (session != 'guest') _guest = false;
      }
    } else if (session != null && session.isNotEmpty && session != 'guest') {
      // A session without a server token cannot be trusted; show the landing page.
      _guest = false;
    }

    _ready = true;
    notifyListeners();
  }

  AppUser _userFor(String email) {
    final savedName = StorageService.instance.getString('$_nameKeyPrefix$email') ?? '';
    return AppUser(
      email: email,
      name: savedName.isNotEmpty ? savedName : email.split('@').first,
      passwordHash: '',
      salt: '',
      createdAt: nowMs(),
    );
  }

  Future<void> _setSession(String? value) async {
    if (value == null) {
      await StorageService.instance.remove(_sessionKey);
    } else {
      await StorageService.instance.setString(_sessionKey, value);
    }
  }

  /// Returns an error message, or `null` on success.
  Future<String?> login(String email, String password) async {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty) return 'Please enter your e-mail address.';
    if (password.isEmpty) return 'Please enter your password.';

    try {
      final session = await ApiService.login(clean, password);
      _user = _userFor(session.user.email);
      _guest = false;
      _startupNotice = null;
      await _setSession(session.user.email);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return 'Could not sign in: $e';
    }
  }

  Future<String?> register(String name, String email, String password) async {
    final clean = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(clean)) {
      return 'Please enter a valid e-mail address.';
    }
    if (password.length < 8) {
      return 'Use at least 8 characters for your password.';
    }

    try {
      final session = await ApiService.register(clean, password);
      _user = _userFor(session.user.email);
      _guest = false;
      _startupNotice = null;
      final short = name.trim().isNotEmpty
          ? name.trim()
          : (clean.contains('@') ? clean.split('@').first : clean);
      if (short.isNotEmpty) {
        _user!.name = short;
        await StorageService.instance.setString('$_nameKeyPrefix$clean', short);
      }
      await _setSession(session.user.email);
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (e) {
      return 'Could not create the account: $e';
    }
  }

  Future<void> continueAsGuest() async {
    await ApiService.logout();
    _user = null;
    _guest = true;
    await _setSession('guest');
    notifyListeners();
  }

  Future<void> signOut() async {
    await ApiService.logout();
    _user = null;
    _guest = false;
    await _setSession(null);
    notifyListeners();
  }

  Future<void> updateName(String name) async {
    final current = _user;
    if (current == null) return;
    current.name = name.trim();
    await StorageService.instance.setString('$_nameKeyPrefix${current.email}', current.name);
    notifyListeners();
  }
}
