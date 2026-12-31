import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

Future<bool> showPortalLoginDialog(BuildContext context) async {
  final device = ProviderScope.containerOf(context).read(deviceInfoProvider);
  final loggedIn = device.isMobile
      ? await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => const _LoginDialog(page: true)),
        )
      : await showDialog<bool>(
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
    builder: (context, session, _) {
      final scheme = Theme.of(context).colorScheme;
      if (session == null) {
        return EmptyStateView(
          framed: true,
          icon: Icons.person_outline,
          title: '登录后同步音乐记录',
          subtitle: '登录后同步歌单与听歌记录',
          action: FilledButton(
            onPressed: () => showPortalLoginDialog(context),
            child: const Text('立即登录'),
          ),
        );
      }
      return AppGlass(
        radius: 24,
        tint: scheme.primaryContainer,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .14),
                    borderRadius: BorderRadius.circular(19),
                  ),
                  child: Icon(
                    Icons.person_outline,
                    size: 30,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.nickname.trim().isEmpty
                            ? '未设置昵称'
                            : session.nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '云端数据已同步',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: _loggingOut ? null : _logout,
                  child: const Text('退出登录'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _LoginDialog extends StatefulWidget {
  const _LoginDialog({this.page = false});
  final bool page;
  @override
  State<_LoginDialog> createState() => _LoginDialogState();
}

class _LoginDialogState extends State<_LoginDialog> {
  final email = TextEditingController();
  final nickname = TextEditingController();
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
    nickname.dispose();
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
        if (nickname.text.trim().isEmpty ||
            nickname.text.trim().runes.length > 32) {
          error = '昵称须为 1 至 32 个字符';
          return;
        }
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
        await Portal.register(
          address,
          secret,
          code.text.trim(),
          nickname: nickname.text.trim(),
        );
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
  Widget build(BuildContext context) {
    final title = registering ? '邮箱注册' : '邮箱登录';
    final fields = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (challenge case final data?)
          _Puzzle(data, (answer) => submit(answer: answer))
        else ...[
          if (registering)
            TextField(
              controller: nickname,
              enabled: !busy,
              maxLength: 32,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '昵称'),
            ),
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
    );
    final actions = <Widget>[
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
      if (!widget.page)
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
    ];
    if (!widget.page) {
      return GlassAlertDialog(
        title: Text(title),
        scrollable: true,
        content: SizedBox(width: 320, child: fields),
        actions: actions,
      );
    }
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          GlassSliverAppBar(title: title),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '登录后同步歌单与听歌记录',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 24),
                      fields,
                      const SizedBox(height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: actions,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> showPortalCaptcha(BuildContext context) => showDialog<String>(
  context: context,
  builder: (_) => const _CaptchaDialog(),
);

class _CaptchaDialog extends StatefulWidget {
  const _CaptchaDialog();
  @override
  State<_CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<_CaptchaDialog> {
  Map<String, dynamic>? challenge;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
      challenge = null;
    });
    try {
      final data = await Portal.generateCaptcha();
      if (mounted) setState(() => challenge = data);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is ApiException ? e.message : '获取滑块失败，请重试');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verify(Map<String, Object> answer) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final token = await Portal.verifyCaptcha(answer);
      if (mounted) Navigator.pop(context, token);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is ApiException ? e.message : '验证失败，请重试';
          challenge = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => GlassAlertDialog(
    title: const Text('滑动验证'),
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (challenge case final data?) _Puzzle(data, verify),
          if (busy) const LinearProgressIndicator(),
          if (error != null) ...[
            Text(
              error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            if (challenge == null && !busy) ...[
              const SizedBox(height: 12),
              RetryRefreshButton.compact(
                tooltip: '重新获取验证',
                onPressed: load,
              ),
            ],
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: busy ? null : load, child: const Text('换一张')),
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
