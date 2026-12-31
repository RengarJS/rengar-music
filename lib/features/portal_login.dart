import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/portal.dart';

Future<bool> showPortalLoginDialog(BuildContext context) async {
  final loggedIn = await showDialog<bool>(
    context: context,
    builder: (_) => const _LoginDialog(),
  );
  return loggedIn == true || Portal.isLoggedIn;
}

class PortalLoginPrompt extends StatelessWidget {
  const PortalLoginPrompt({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (compact) {
      return Card(
        child: ListTile(
          leading: CircleAvatar(child: Icon(icon, size: 21)),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: FilledButton.tonal(
            onPressed: () => showPortalLoginDialog(context),
            child: const Text('登录'),
          ),
          onTap: () => showPortalLoginDialog(context),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 54, 32, 42),
      child: Column(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: .65),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: scheme.primary),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 13,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => showPortalLoginDialog(context),
            child: const Text('立即登录'),
          ),
        ],
      ),
    );
  }
}

class PortalAccountCard extends StatefulWidget {
  const PortalAccountCard({super.key});

  @override
  State<PortalAccountCard> createState() => _PortalAccountCardState();
}

class _PortalAccountCardState extends State<PortalAccountCard> {
  bool _loggingOut = false;

  Future<void> _logout() async {
    if (_loggingOut) return;
    setState(() => _loggingOut = true);
    try {
      await Portal.logout();
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Portal.session,
    builder: (context, session, _) => Card(
      child: ListTile(
        leading: const CircleAvatar(child: Icon(Icons.person_outline)),
        title: Text(
          session?.email ?? '登录',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          session == null ? '登录后云端同步歌单、播放记录与听歌排行' : '云端数据已同步',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: session == null
            ? const Icon(Icons.chevron_right)
            : TextButton(
                onPressed: _loggingOut ? null : _logout,
                child: const Text('退出登录'),
              ),
        onTap: session != null ? null : () => showPortalLoginDialog(context),
      ),
    ),
  );
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog();
  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final email = TextEditingController();
  final password = TextEditingController();
  final code = TextEditingController();
  bool registering = false;
  String? notice;
  Timer? resendTimer;
  int remaining = 0;
  Map<String, dynamic>? challenge;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    resendTimer?.cancel();
    code.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit({
    Map<String, Object>? answer,
    bool register = false,
  }) async {
    if (busy) return;
    final address = email.text.trim();
    if (address.length > 254 ||
        address.codeUnits.any((c) => c > 127) ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address) ||
        (!registering && password.text.isEmpty)) {
      setState(() => error = registering ? '请输入有效邮箱' : '请输入有效邮箱和密码');
      return;
    }
    setState(() {
      notice = null;
      busy = true;
      error = null;
      challenge = null;
    });
    try {
      if (register) {
        final secret = password.text;
        if (!RegExp('[A-Z]').hasMatch(secret) ||
            !RegExp('[a-z]').hasMatch(secret) ||
            !RegExp('[0-9]').hasMatch(secret) ||
            utf8.encode(secret).length > 72) {
          error = '密码须包含大小写英文字母和数字，最长 72 字节';
          return;
        }
        if (!RegExp(r'^[0-9]{6}$').hasMatch(code.text.trim())) {
          error = '请输入 6 位邮箱验证码';
          return;
        }
        await Portal.register(address, secret, code.text.trim());
        if (!mounted) return;
        registering = false;
        code.clear();
        notice = '注册成功，请登录';
        return;
      }
      if (answer == null) {
        challenge = await Portal.generateCaptcha();
        return;
      }
      final verified = await Portal.verifyCaptcha(answer);
      if (!mounted) return;
      if (registering) {
        await Portal.sendCode(address, verified);
        if (!mounted) return;
        notice = '验证码已发送，5 分钟内有效';
        code.clear();
        remaining = 60;
        resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
          setState(() => remaining = 60 - timer.tick);
          if (remaining <= 0) timer.cancel();
        });
        return;
      }
      final login = await Portal.login(address, password.text, verified);
      if (!mounted) return;
      await Portal.acceptLogin(login);
      if (!mounted) return;
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      error = e.message;
    } on FormatException catch (e) {
      error = e.message;
    } catch (_) {
      error = '登录或注册失败，请重试';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => GlassAlertDialog(
    title: Text(registering ? '邮箱注册' : '邮箱登录'),
    scrollable: true,
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (challenge case final data?)
            _Puzzle(data, (answer) => submit(answer: answer))
          else ...[
            TextField(
              controller: email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '邮箱'),
            ),
            TextField(
              controller: password,
              enabled: !busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: registering
                  ? TextInputAction.next
                  : TextInputAction.done,
              onSubmitted: registering ? null : (_) => submit(),
              decoration: const InputDecoration(labelText: '密码'),
            ),
            if (registering)
              TextField(
                controller: code,
                enabled: !busy,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                onSubmitted: (_) => submit(register: true),
                decoration: InputDecoration(
                  labelText: '邮箱验证码',
                  suffixIcon: TextButton(
                    onPressed: busy || remaining > 0 ? null : () => submit(),
                    child: Text(remaining > 0 ? '${remaining}s 后重发' : '发送验证码'),
                  ),
                ),
              ),
          ],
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
      if (challenge == null)
        TextButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  registering = !registering;
                  error = notice = null;
                  password.clear();
                  code.clear();
                }),
          child: Text(registering ? '去登录' : '去注册'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: busy
            ? null
            : () => submit(register: registering && challenge == null),
        child: Text(
          challenge != null
              ? '换一张'
              : registering
              ? '注册'
              : '登录',
        ),
      ),
    ],
  );
}

class _Puzzle extends StatefulWidget {
  const _Puzzle(this.data, this.verify);
  final Map<String, dynamic> data;
  final ValueChanged<Map<String, Object>> verify;
  @override
  State<_Puzzle> createState() => _PuzzleState();
}

class _PuzzleState extends State<_Puzzle> {
  double x = 0;
  final watch = Stopwatch();
  final trail = <Map<String, num>>[];

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final double width = data['width'],
        height = data['height'],
        size = data['puzzleSize'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              children: [
                Image.memory(
                  data['backgroundImage'],
                  width: width,
                  height: height,
                ),
                Positioned(
                  left: x,
                  top: data['y'],
                  child: Image.memory(
                    data['puzzleImage'],
                    width: size,
                    height: size,
                  ),
                ),
              ],
            ),
          ),
        ),
        const Text('拖动滑块完成拼图'),
        Slider(
          value: x,
          max: width - size,
          onChangeStart: (_) {
            watch
              ..reset()
              ..start();
            trail.clear();
          },
          onChanged: (value) {
            setState(() => x = value);
            if (trail.length < 500) {
              trail.add({
                'x': x,
                'y': data['y'],
                't': watch.elapsedMilliseconds,
              });
            }
          },
          onChangeEnd: (value) => widget.verify({
            'captchaId': data['captchaId'],
            'x': value,
            'duration': watch.elapsedMilliseconds,
            'trail': trail,
          }),
        ),
      ],
    );
  }
}
