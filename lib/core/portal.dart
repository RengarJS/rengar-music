import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

typedef PortalSession = ({
  String email,
  String nickname,
  String token,
  int? userId,
  DateTime? expiresAt,
});

class PortalAuthRequiredException implements Exception {
  const PortalAuthRequiredException([this.message = '请先登录账号']);
  final String message;

  @override
  String toString() => message;
}

class Portal {
  static const storageKey = 'portal.session';
  static const defaultSessionDuration = Duration(days: 30);

  static final session = ValueNotifier<PortalSession?>(null);
  static Timer? _expiry;
  static Future<void>? _initFuture;
  static bool _handlingUnauthorized = false;

  static ApiClient _api = _defaultApi();

  static ApiClient _defaultApi() => ApiClient(
    tokenProvider: () => session.value?.token,
    onUnauthorized: _handleUnauthorized,
  );

  static ApiClient get api => _api;

  static bool get isLoggedIn => session.value != null;

  @visibleForTesting
  static void configureApi(ApiClient client) {
    _api = client;
  }

  @visibleForTesting
  static void resetForTest() {
    _expiry?.cancel();
    _expiry = null;
    _initFuture = null;
    _handlingUnauthorized = false;
    session.value = null;
    _api = _defaultApi();
  }

  static Future<void> _handleUnauthorized() async {
    if (_handlingUnauthorized || session.value == null) return;
    _handlingUnauthorized = true;
    try {
      await logout(remote: false);
    } finally {
      _handlingUnauthorized = false;
    }
  }

  static Future<void> initialize({
    SharedPreferences? prefs,
    bool verifyRemote = true,
  }) =>
      _initFuture ??= _restoreSession(prefs: prefs, verifyRemote: verifyRemote);

  static Future<void> _restoreSession({
    SharedPreferences? prefs,
    required bool verifyRemote,
  }) async {
    try {
      final storage = prefs ?? await SharedPreferences.getInstance();
      final raw = storage.getString(storageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        await storage.remove(storageKey);
        return;
      }
      final email = decoded['email'];
      final token = decoded['token'];
      if (email is! String ||
          email.isEmpty ||
          token is! String ||
          token.isEmpty) {
        await storage.remove(storageKey);
        return;
      }
      final expiresAt = decoded['expiresAt'] is String
          ? DateTime.tryParse(decoded['expiresAt'] as String)?.toUtc()
          : null;
      if (expiresAt != null && !expiresAt.isAfter(DateTime.now().toUtc())) {
        await storage.remove(storageKey);
        return;
      }
      final userId = decoded['userId'] is num
          ? (decoded['userId'] as num).toInt()
          : null;
      _setSession((
        email: email,
        nickname: decoded['nickname'] is String
            ? decoded['nickname'] as String
            : '',
        token: token,
        userId: userId,
        expiresAt: expiresAt,
      ));
      if (verifyRemote) {
        await refreshSession(prefs: storage);
      }
    } catch (_) {
      // Never block app startup if persisted session cannot be read.
    }
  }

  static Future<bool> refreshSession({SharedPreferences? prefs}) async {
    final current = session.value;
    if (current == null) return false;
    try {
      final data = await _api.post('portal/auth/me', const {});
      if (session.value?.token != current.token) return false;
      final email =
          data['email'] is String && (data['email'] as String).isNotEmpty
          ? data['email'] as String
          : current.email;
      final userId = data['id'] is num
          ? (data['id'] as num).toInt()
          : current.userId;
      final expiresAt = data['expiresAt'] is String
          ? DateTime.tryParse(data['expiresAt'] as String)?.toUtc()
          : current.expiresAt;
      final updated = (
        email: email,
        nickname: data['nickname'] is String
            ? data['nickname'] as String
            : current.nickname,
        token: current.token,
        userId: userId,
        expiresAt: expiresAt,
      );
      _setSession(updated);
      await _persistSession(updated, prefs: prefs);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await logout(remote: false, prefs: prefs);
        return false;
      }
      // Keep local session when temporarily offline or server unreachable.
      return true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> logout({
    bool remote = true,
    SharedPreferences? prefs,
  }) async {
    final token = session.value?.token;
    _expiry?.cancel();
    _expiry = null;
    session.value = null;
    try {
      final storage = prefs ?? await SharedPreferences.getInstance();
      await storage.remove(storageKey);
    } catch (_) {}
    if (remote && token != null && token.isNotEmpty) {
      try {
        await _api.postBool('portal/auth/logout', const {}, true, token);
      } catch (_) {
        // Local logout always succeeds even when offline or token already expired.
      }
    }
  }

  static Future<Map<String, dynamic>> generateCaptcha() async {
    final data = await _api.post('portal/captcha/generate', const {}, false);
    try {
      return {
        for (final key in ['width', 'height', 'puzzleSize', 'y'])
          key: (data[key] as num).toDouble(),
        for (final key in ['backgroundImage', 'puzzleImage'])
          key: UriData.parse(data[key]).contentAsBytes(),
        'captchaId': data['captchaId'] as String,
      };
    } on TypeError {
      throw const ApiException('滑块数据异常');
    } on FormatException {
      throw const ApiException('滑块数据异常');
    }
  }

  static Future<String> verifyCaptcha(Map<String, Object> answer) async {
    final data = await _api.post('portal/captcha/verify', answer, false);
    final token = data['captchaToken'];
    if (token is! String || token.isEmpty) throw const ApiException('滑块验证凭证缺失');
    return token;
  }

  static Future<void> sendCode(String email, String captchaToken) async {
    await _api.post('portal/auth/send-code', {
      'email': email,
      'captchaToken': captchaToken,
    }, false);
  }

  static Future<void> register(
    String email,
    String password,
    String code, {
    String nickname = '',
  }) async {
    await _api.post('portal/auth/register', {
      'email': email,
      'password': password,
      'code': code,
      'nickname': nickname,
    }, false);
  }

  static Future<Map<String, dynamic>> login(
    String email,
    String password,
    String captchaToken,
  ) => _api.post('portal/auth/login', {
    'email': email,
    'password': password,
    'captchaToken': captchaToken,
  }, false);

  static Future<void> acceptLogin(
    Map<String, dynamic> data, {
    SharedPreferences? prefs,
  }) async {
    if (data case {'email': final String email, 'token': final String token}
        when email.isNotEmpty && token.isNotEmpty) {
      final userId = data['id'] is num ? (data['id'] as num).toInt() : null;
      final parsedExpiry = data['expiresAt'] is String
          ? DateTime.tryParse(data['expiresAt'] as String)?.toUtc()
          : null;
      final expiresAt =
          parsedExpiry ?? DateTime.now().toUtc().add(defaultSessionDuration);
      final next = (
        email: email,
        nickname: data['nickname'] is String ? data['nickname'] as String : '',
        token: token,
        userId: userId,
        expiresAt: expiresAt,
      );
      _setSession(next);
      await _persistSession(next, prefs: prefs);
    } else {
      throw const FormatException('登录信息不完整');
    }
  }

  static Future<void> updateNickname(String nickname) async {
    final current = session.value;
    if (current == null) throw const PortalAuthRequiredException();
    await _api.post('portal/auth/nickname', {'nickname': nickname});
    final latest = session.value;
    if (latest == null || latest.token != current.token) return;
    final updated = (
      email: latest.email,
      nickname: nickname.trim(),
      token: latest.token,
      userId: latest.userId,
      expiresAt: latest.expiresAt,
    );
    _setSession(updated);
    await _persistSession(updated);
  }

  static Future<void> sendChangeEmailCode(
    String email,
    String password,
    String captchaToken,
  ) async {
    await _api.post('portal/auth/email/send-code', {
      'email': email,
      'password': password,
      'captchaToken': captchaToken,
    });
  }

  static Future<void> changeEmail(
    String email,
    String password,
    String code,
  ) async {
    final current = session.value;
    if (current == null) throw const PortalAuthRequiredException();
    final data = await _api.post('portal/auth/email', {
      'email': email,
      'password': password,
      'code': code,
    });
    final latest = session.value;
    if (latest == null || latest.token != current.token) return;
    final updated = (
      email: data['email'] as String,
      nickname: latest.nickname,
      token: latest.token,
      userId: latest.userId,
      expiresAt: latest.expiresAt,
    );
    _setSession(updated);
    await _persistSession(updated);
  }

  static Future<void> changePassword(
    String password,
    String newPassword,
    String captchaToken,
  ) async {
    await _api.post('portal/auth/password', {
      'password': password,
      'newPassword': newPassword,
      'captchaToken': captchaToken,
    });
  }

  static void _setSession(PortalSession next) {
    _expiry?.cancel();
    _expiry = null;
    if (next.expiresAt case final expiry?) {
      final remaining = expiry.difference(DateTime.now().toUtc());
      if (remaining <= Duration.zero) {
        session.value = null;
        return;
      }
      // Dart Timer caps cleanly; schedule renewal check / logout when expired.
      _expiry = Timer(remaining, () {
        unawaited(logout(remote: false));
      });
    }
    session.value = next;
  }

  static Future<void> _persistSession(
    PortalSession value, {
    SharedPreferences? prefs,
  }) async {
    try {
      final storage = prefs ?? await SharedPreferences.getInstance();
      await storage.setString(
        storageKey,
        jsonEncode({
          'email': value.email,
          'nickname': value.nickname,
          'token': value.token,
          if (value.userId != null) 'userId': value.userId,
          if (value.expiresAt != null)
            'expiresAt': value.expiresAt!.toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }
}
