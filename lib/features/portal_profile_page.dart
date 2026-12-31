import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';

class PortalProfilePage extends StatelessWidget {
  const PortalProfilePage({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Portal.session,
    builder: (context, session, _) {
      if (session == null) {
        return const SingleChildScrollView(
          child: PortalLoginPrompt(
            icon: Icons.person_outline,
            title: '登录后管理个人资料',
            subtitle: '登录后可以修改昵称、邮箱和密码。',
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          GlassCard(
            child: Column(
              children: [
                ListTile(
                  title: const Text('昵称'),
                  subtitle: Text(
                    session.nickname.isEmpty ? '未设置' : session.nickname,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _edit(context, _ProfileField.nickname),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  title: const Text('邮箱'),
                  subtitle: Text(session.email),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _edit(context, _ProfileField.email),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  title: const Text('修改密码'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _edit(context, _ProfileField.password),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  void _edit(BuildContext context, _ProfileField field) => showDialog<void>(
    context: context,
    builder: (_) => _ProfileEditDialog(field),
  );
}

enum _ProfileField { nickname, email, password }

class _ProfileEditDialog extends StatefulWidget {
  const _ProfileEditDialog(this.field);
  final _ProfileField field;
  @override
  State<_ProfileEditDialog> createState() => _ProfileEditDialogState();
}

class _ProfileEditDialogState extends State<_ProfileEditDialog> {
  final value = TextEditingController();
  final currentPassword = TextEditingController();
  final code = TextEditingController();
  Timer? timer;
  int remaining = 0;
  bool busy = false;
  String? error;
  String? notice;

  @override
  void initState() {
    super.initState();
    if (widget.field == _ProfileField.nickname) {
      value.text = Portal.session.value?.nickname ?? '';
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    value.dispose();
    currentPassword.dispose();
    code.dispose();
    super.dispose();
  }

  String? validate() {
    final input = value.text.trim();
    if (widget.field == _ProfileField.nickname) {
      if (input.isEmpty || input.runes.length > 32) return '昵称须为 1 至 32 个字符';
      return null;
    }
    if (currentPassword.text.isEmpty) return '请输入当前密码';
    if (widget.field == _ProfileField.email) {
      if (input.length > 254 ||
          input.codeUnits.any((c) => c > 127) ||
          !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(input)) {
        return '请输入有效邮箱';
      }
      if (input.toLowerCase() == Portal.session.value?.email.toLowerCase()) {
        return '新邮箱与当前邮箱相同';
      }
    } else if (!RegExp('[A-Z]').hasMatch(value.text) ||
        !RegExp('[a-z]').hasMatch(value.text) ||
        !RegExp('[0-9]').hasMatch(value.text) ||
        utf8.encode(value.text).length > 72) {
      return '密码须包含大小写英文字母和数字，最长 72 字节';
    }
    return null;
  }

  Future<void> sendCode() async {
    final invalid = validate();
    if (invalid != null) {
      setState(() => error = invalid);
      return;
    }
    setState(() {
      busy = true;
      error = notice = null;
    });
    try {
      final token = await showPortalCaptcha(context);
      if (!mounted || token == null) return;
      await Portal.sendChangeEmailCode(
        value.text.trim(),
        currentPassword.text,
        token,
      );
      if (!mounted) return;
      setState(() {
        notice = '验证码已发送，5 分钟内有效';
        remaining = 60;
      });
      timer?.cancel();
      timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() => remaining--);
        if (remaining <= 0) timer.cancel();
      });
    } catch (e) {
      if (mounted) {
        setState(() => error = e is ApiException ? e.message : '发送失败，请重试');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    final invalid = validate();
    if (invalid != null) {
      setState(() => error = invalid);
      return;
    }
    if (widget.field == _ProfileField.email &&
        !RegExp(r'^\d{6}$').hasMatch(code.text.trim())) {
      setState(() => error = '请输入 6 位邮箱验证码');
      return;
    }
    setState(() {
      busy = true;
      error = notice = null;
    });
    try {
      switch (widget.field) {
        case _ProfileField.nickname:
          await Portal.updateNickname(value.text.trim());
        case _ProfileField.email:
          await Portal.changeEmail(
            value.text.trim(),
            currentPassword.text,
            code.text.trim(),
          );
        case _ProfileField.password:
          final token = await showPortalCaptcha(context);
          if (!mounted || token == null) return;
          await Portal.changePassword(currentPassword.text, value.text, token);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is ApiException ? e.message : '保存失败，请重试');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.field) {
      _ProfileField.nickname => '修改昵称',
      _ProfileField.email => '修改邮箱',
      _ProfileField.password => '修改密码',
    };
    return GlassAlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.field != _ProfileField.nickname)
              TextField(
                controller: currentPassword,
                enabled: !busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: '当前密码'),
              ),
            TextField(
              controller: value,
              enabled: !busy,
              obscureText: widget.field == _ProfileField.password,
              autocorrect: widget.field != _ProfileField.password,
              enableSuggestions: widget.field != _ProfileField.password,
              keyboardType: widget.field == _ProfileField.email
                  ? TextInputType.emailAddress
                  : TextInputType.text,
              maxLength: widget.field == _ProfileField.nickname ? 32 : null,
              decoration: InputDecoration(
                labelText: switch (widget.field) {
                  _ProfileField.nickname => '昵称',
                  _ProfileField.email => '新邮箱',
                  _ProfileField.password => '新密码',
                },
              ),
            ),
            if (widget.field == _ProfileField.email)
              TextField(
                controller: code,
                enabled: !busy,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(
                  labelText: '邮箱验证码',
                  suffixIcon: TextButton(
                    onPressed: busy || remaining > 0 ? null : sendCode,
                    child: Text(remaining > 0 ? '${remaining}s 后重发' : '发送验证码'),
                  ),
                ),
              ),
            if (notice != null) Text(notice!),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: busy ? null : save, child: const Text('保存')),
      ],
    );
  }
}
