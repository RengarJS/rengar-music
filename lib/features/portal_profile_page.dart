import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/portal_validation.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/settings_action.dart';
import 'package:solar_icons/solar_icons.dart';

class PortalProfilePage extends StatelessWidget {
  const PortalProfilePage({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Portal.session,
    builder: (context, session, _) {
      if (session == null) {
        return const SingleChildScrollView(
          child: PortalLoginPrompt(
            icon: SolarIconsOutline.userRounded,
            title: '登录后管理个人资料',
            subtitle: '登录后可以修改昵称、邮箱和密码。',
          ),
        );
      }
      return ListView(
        padding: settingsPagePadding(context),
        children: [
          AppSection(
            children: [
              AppListRow(
                title: const Text('昵称'),
                subtitle: Text(
                  session.nickname.isEmpty ? '未设置' : session.nickname,
                ),
                showChevron: true,
                onTap: () => _edit(context, _ProfileField.nickname),
              ),
              AppListRow(
                title: const Text('邮箱'),
                subtitle: Text(session.email),
                showChevron: true,
                onTap: () => _edit(context, _ProfileField.email),
              ),
              AppListRow(
                title: const Text('修改密码'),
                showChevron: true,
                onTap: () => _edit(context, _ProfileField.password),
              ),
            ],
          ),
          const SizedBox(height: 22),
          AppSection(
            children: [
              AppListRow(
                title: Text(
                  '退出登录',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () => confirmPortalLogout(context),
              ),
            ],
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
      if (!validPortalEmail(input)) {
        return '请输入有效邮箱';
      }
      if (input.toLowerCase() == Portal.session.value?.email.toLowerCase()) {
        return '新邮箱与当前邮箱相同';
      }
    } else if (!validPortalPassword(value.text)) {
      return portalPasswordHint;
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
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.field != _ProfileField.nickname) ...[
              TextField(
                controller: currentPassword,
                enabled: !busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(labelText: '当前密码'),
              ),
              const SizedBox(height: 12),
            ],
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
            if (widget.field == _ProfileField.email) ...[
              const SizedBox(height: 12),
              TextField(
                controller: code,
                enabled: !busy,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: InputDecoration(
                  labelText: '邮箱验证码',
                  suffixIcon: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: GlassButton.ghost(
                      compact: true,
                      foregroundColor: Theme.of(context).colorScheme.primary,
                      onPressed: busy || remaining > 0 ? null : sendCode,
                      label: Text(
                        remaining > 0 ? '${remaining}s 后重发' : '发送验证码',
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (notice != null) ...[
              const SizedBox(height: 10),
              Text(
                notice!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
            if (busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        GlassButton.ghost(
          onPressed: busy ? null : () => Navigator.pop(context),
          label: const Text('取消'),
        ),
        GlassButton.primary(
          onPressed: busy ? null : save,
          label: const Text('保存'),
        ),
      ],
    );
  }
}
