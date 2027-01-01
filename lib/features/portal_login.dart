import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rengar_music/core/app_ui.dart';
import 'package:rengar_music/core/device_info.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/api_client.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/core/portal_validation.dart';
import 'package:rengar_music/features/widgets/state_views.dart';
import 'package:solar_icons/solar_icons.dart';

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

Future<void> confirmPortalLogout(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => GlassAlertDialog(
      title: const Text('退出登录'),
      content: const Text('确定要退出当前账号吗？'),
      actions: [
        GlassButton.ghost(
          onPressed: () => Navigator.pop(context, false),
          label: const Text('取消'),
        ),
        GlassButton.primary(
          onPressed: () => Navigator.pop(context, true),
          label: const Text('退出登录'),
        ),
      ],
    ),
  );
  if (confirmed == true) await Portal.logout();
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
    if (compact) {
      return GlassCard(
        radius: 16,
        child: AppListRow(
          leading: SettingsIconBadge(icon: icon, size: 38, iconSize: 19),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: GlassButton.primary(
            compact: true,
            onPressed: () => showPortalLoginDialog(context),
            label: const Text('登录'),
          ),
          onTap: () => showPortalLoginDialog(context),
        ),
      );
    }
    return EmptyStateView(
      icon: icon,
      title: title,
      subtitle: subtitle,
      action: GlassButton.primary(
        onPressed: () => showPortalLoginDialog(context),
        label: const Text('立即登录'),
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
      await confirmPortalLogout(context);
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: Portal.session,
    builder: (context, session, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final dark = theme.brightness == Brightness.dark;
      if (session == null) {
        return EmptyStateView(
          framed: true,
          icon: SolarIconsOutline.userRounded,
          title: '登录后同步音乐记录',
          subtitle: '登录后同步歌单与听歌记录',
          action: GlassButton.primary(
            onPressed: () => showPortalLoginDialog(context),
            label: const Text('立即登录'),
          ),
        );
      }
      return GlassCard(
        radius: 20,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              SettingsIconBadge(
                icon: SolarIconsBold.userRounded,
                color: scheme.primary,
                size: 52,
                iconSize: 25,
                radius: 16,
              ),
              const SizedBox(width: 15),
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
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dark
                                ? const Color(0xff5cd69a)
                                : const Color(0xff2d9d68),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '云端数据已同步',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              GlassButton.secondary(
                compact: true,
                onPressed: _loggingOut ? null : _logout,
                label: const Text('退出登录'),
              ),
            ],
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
    if (!validPortalEmail(address)) {
      setState(() => error = '请输入有效邮箱');
      return;
    }
    if (registering && !validPortalPassword(password.text)) {
      setState(() => error = portalPasswordHint);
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
          if (registering) ...[
            TextField(
              controller: nickname,
              enabled: !busy,
              maxLength: 32,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: '昵称'),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: email,
            enabled: !busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: '邮箱'),
          ),
          const SizedBox(height: 12),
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
            decoration: InputDecoration(
              labelText: '密码',
              helperText: registering ? portalPasswordHint : null,
              helperMaxLines: 2,
            ),
          ),
          if (registering) ...[
            const SizedBox(height: 12),
            TextField(
              controller: code,
              enabled: !busy,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              onSubmitted: (_) => submit(register: true),
              decoration: InputDecoration(
                labelText: '邮箱验证码',
                suffixIcon: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: GlassButton.ghost(
                    compact: true,
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    onPressed: busy || remaining > 0 ? null : () => submit(),
                    label: Text(remaining > 0 ? '${remaining}s 后重发' : '发送验证码'),
                  ),
                ),
              ),
            ),
          ],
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
    );
    final actions = <Widget>[
      if (challenge == null)
        GlassButton.ghost(
          onPressed: busy
              ? null
              : () => setState(() {
                  registering = !registering;
                  error = notice = null;
                  password.clear();
                  code.clear();
                }),
          label: Text(registering ? '去登录' : '去注册'),
        ),
      if (!widget.page)
        GlassButton.ghost(
          onPressed: () => Navigator.pop(context, false),
          label: const Text('取消'),
        ),
      GlassButton.primary(
        onPressed: busy
            ? null
            : () => submit(register: registering && challenge == null),
        label: Text(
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
        content: SizedBox(width: 340, child: fields),
        actions: actions,
      );
    }
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          GlassSliverAppBar(title: title),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '登录后同步歌单与听歌记录',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      GlassCard(
                        radius: 20,
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: fields,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          for (final (index, action) in actions.indexed) ...[
                            if (index > 0) const SizedBox(width: 8),
                            action,
                          ],
                        ],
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
              RetryRefreshButton.compact(tooltip: '重新获取验证', onPressed: load),
            ],
          ],
        ],
      ),
    ),
    actions: [
      GlassButton.ghost(
        onPressed: () => Navigator.pop(context),
        label: const Text('取消'),
      ),
      GlassButton.secondary(
        onPressed: busy ? null : load,
        label: const Text('换一张'),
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
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: FittedBox(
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
        ),
        const SizedBox(height: 10),
        Text(
          '拖动滑块完成拼图',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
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
