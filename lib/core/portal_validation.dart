import 'dart:convert';

const portalPasswordHint = '密码须包含大小写英文字母和数字，最长 72 字节';

final _emailPattern = RegExp(
  r"^[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[a-zA-Z0-9!#$%&'*+/=?^_`{|}~-]+)*@(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z](?:[a-zA-Z0-9-]*[a-zA-Z0-9])?$",
);

bool validPortalEmail(String email) {
  final match = _emailPattern.firstMatch(email);
  return email.length <= 254 && match != null && match.end == email.length;
}

bool validPortalPassword(String password) =>
    RegExp('[A-Z]').hasMatch(password) &&
    RegExp('[a-z]').hasMatch(password) &&
    RegExp('[0-9]').hasMatch(password) &&
    utf8.encode(password).length <= 72;
