import 'dart:async';

import 'package:rengar_music/core/app_errors.dart';
import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/features/startup_screen.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

/// Blocks access to the app until the user has accepted the statement.
class UsageStatementGate extends StatefulWidget {
  const UsageStatementGate({
    super.key,
    required this.child,
    required this.onAccepted,
    this.initialAccepted,
  });

  static const preferenceKey = 'usage_statement_accepted_v1';
  final Widget child;
  final Future<void> Function() onAccepted;
  final bool? initialAccepted;

  @override
  State<UsageStatementGate> createState() => _UsageStatementGateState();
}

class _UsageStatementGateState extends State<UsageStatementGate> {
  final _confirmation = TextEditingController();
  bool? _accepted;
  bool _saving = false;
  bool _initializing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAccepted;
    if (initial != null) {
      _accepted = initial;
      _initializing = initial;
      if (initial) unawaited(_initialize(notifyStart: false));
      return;
    }
    _load();
  }

  Future<void> _load() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final accepted =
          preferences.getBool(UsageStatementGate.preferenceKey) ?? false;
      if (!mounted) return;
      setState(() {
        _accepted = accepted;
        _error = null;
        _initializing = accepted;
      });
      if (accepted) await _initialize();
    } catch (_) {
      if (mounted) {
        AppErrors.report(Exception('无法读取同意状态'));
        setState(() => _error = 'load');
      }
    }
  }

  Future<void> _accept() async {
    if (_saving || _confirmation.text.trim() != '我已阅读并同意') return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setBool(UsageStatementGate.preferenceKey, true)) {
        throw StateError('Unable to save acceptance');
      }
      if (!mounted) return;
      setState(() {
        _accepted = true;
        _initializing = true;
      });
      await _initialize();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'save';
          AppErrors.report(Exception('无法保存同意状态'));
        });
      }
    }
  }

  Future<void> _initialize({bool notifyStart = true}) async {
    if (notifyStart) {
      setState(() {
        _initializing = true;
        _error = null;
      });
    }
    try {
      await widget.onAccepted();
      if (mounted) setState(() => _initializing = false);
    } catch (_) {
      if (mounted) {
        AppErrors.report(Exception('初始化音乐数据失败'));
        setState(() {
          _initializing = false;
          _error = 'initialize';
        });
      }
    }
  }

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_accepted == true) {
      if (_initializing) return const StartupScreen();
      if (_error == 'initialize') {
        return Scaffold(
          body: Center(
            child: RetryRefreshButton(
              onPressed: _initialize,
              tooltip: '重新加载',
              diameter: 48,
              iconSize: 24,
              target: const Size.square(54),
            ),
          ),
        );
      }
      return widget.child;
    }
    if (_accepted == null) {
      if (_error == null) return const StartupScreen();
      return Scaffold(
        body: Center(
          child: RetryRefreshButton(
            onPressed: _load,
            tooltip: '重新加载',
            diameter: 48,
            iconSize: 24,
            target: const Size.square(54),
          ),
        ),
      );
    }

    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          SolarIconsOutline.infoCircle,
                          size: 28,
                          color: context.silk.accentText,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '使用声明',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    const GlassCard(
                      radius: 18,
                      child: Padding(
                        padding: EdgeInsets.all(18),
                        child: Text(
                          '1. 本软件仅提供音乐管理和播放工具，不提供、运营或内置任何音乐接口服务，也不存储或提供音乐资源。\n\n'
                          '2. 音源及相关服务由用户自行选择和配置，其内容、可用性及安全性由相应第三方负责。使用第三方服务时，请遵守其使用规则并注意保护个人信息。\n\n'
                          '3. 请尊重音乐作品及相关内容的知识产权，仅在获得合法授权或法律允许的范围内使用本软件，不得利用本软件从事侵权或其他违法活动。\n\n'
                          '4. 本软件的数据保存在本地设备。更换设备时，可通过导出和导入功能迁移数据。',
                          style: TextStyle(height: 1.55),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _confirmation,
                      enabled: !_saving,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: '请输入“我已阅读并同意”',
                      ),
                    ),
                    const SizedBox(height: 16),
                    GlassButton.primary(
                      expanded: true,
                      onPressed:
                          !_saving && _confirmation.text.trim() == '我已阅读并同意'
                          ? _accept
                          : null,
                      label: Text(_saving ? '正在保存…' : '同意并继续'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
