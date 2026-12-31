import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api_client.dart';

typedef PortalSession = ({String email, String token});

class Portal {
  static final session = ValueNotifier<PortalSession?>(null);
  static Timer? _expiry;

  static void logout() {
    _expiry?.cancel();
    session.value = null;
  }

  static const _api = ApiClient();

  static Future<Map<String, dynamic>> generateCaptcha() async {
    final data = await _api.post('portal/captcha/generate', {});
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
    final data = await _api.post('portal/captcha/verify', answer);
    final token = data['captchaToken'];
    if (token is! String || token.isEmpty) throw const ApiException('滑块验证凭证缺失');
    return token;
  }

  static Future<void> sendCode(String email, String captchaToken) async {
    await _api.post('portal/auth/send-code', {
      'email': email,
      'captchaToken': captchaToken,
    });
  }

  static Future<void> register(
    String email,
    String password,
    String code,
  ) async {
    await _api.post('portal/auth/register', {
      'email': email,
      'password': password,
      'code': code,
    });
  }

  static Future<Map<String, dynamic>> login(
    String email,
    String password,
    String captchaToken,
  ) => _api.post('portal/auth/login', {
    'email': email,
    'password': password,
    'captchaToken': captchaToken,
  });

  static void acceptLogin(Map<String, dynamic> data) {
    if (data case {'email': final String email, 'token': final String token}
        when email.isNotEmpty && token.isNotEmpty) {
      _expiry?.cancel();
      _expiry = Timer(const Duration(hours: 24), logout);
      session.value = (email: email, token: token);
    } else {
      throw const FormatException('登录信息不完整');
    }
  }
}
