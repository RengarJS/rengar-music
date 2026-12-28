import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/bubble_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rengar_music/core/settings_icon.dart';
import 'package:solar_icons/solar_icons.dart';

/// Handles native window close requests without affecting explicit tray quits.
class DesktopCloseController {
  DesktopCloseController(this.navigatorKey, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('rengar_music/desktop_close');

  static const preferenceKey = 'desktop_close_action';
  static final preferenceChanges = ValueNotifier<int>(0);
  final GlobalKey<NavigatorState> navigatorKey;
  final MethodChannel _channel;
  bool _handling = false;

  void start() => _channel.setMethodCallHandler((call) async {
    if (call.method == 'requestClose') await requestClose();
  });

  Future<void> requestClose() async {
    if (_handling) return;
    _handling = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      var action = prefs.getString(preferenceKey);
      if (action != 'minimize' && action != 'quit') {
        final context = navigatorKey.currentContext;
        if (context == null || !context.mounted) return;
        var remember = false;
        final choice = await showDialog<({String action, bool remember})>(
          context: context,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => GlassAlertDialog(
              title: const Text('关闭窗口'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('请选择隐藏到后台或退出应用。'),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text('记住我的选择'),
                    value: remember,
                    onChanged: (value) =>
                        setDialogState(() => remember = value ?? false),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, (
                    action: 'minimize',
                    remember: remember,
                  )),
                  child: const Text('隐藏到后台'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, (
                    action: 'quit',
                    remember: remember,
                  )),
                  child: const Text('退出应用'),
                ),
              ],
            ),
          ),
        );
        if (choice == null) return;
        action = choice.action;
        if (choice.remember) {
          await prefs.setString(preferenceKey, action);
          preferenceChanges.value++;
        }
      }
      await _channel.invokeMethod<void>(action!);
    } finally {
      _handling = false;
    }
  }

  void dispose() => _channel.setMethodCallHandler(null);
}

class DesktopCloseSetting extends StatefulWidget {
  const DesktopCloseSetting({super.key});

  @override
  State<DesktopCloseSetting> createState() => _DesktopCloseSettingState();
}

class _DesktopCloseSettingState extends State<DesktopCloseSetting> {
  String action = 'ask';

  @override
  void initState() {
    super.initState();
    DesktopCloseController.preferenceChanges.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    DesktopCloseController.preferenceChanges.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(DesktopCloseController.preferenceKey);
    if (mounted) {
      setState(
        () => action = saved == 'minimize' || saved == 'quit' ? saved! : 'ask',
      );
    }
  }

  Future<void> _select(String value) async {
    setState(() => action = value);
    final prefs = await SharedPreferences.getInstance();
    if (value == 'ask') {
      await prefs.remove(DesktopCloseController.preferenceKey);
    } else {
      await prefs.setString(DesktopCloseController.preferenceKey, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cardColor = theme.brightness == Brightness.dark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainerLowest;
    return GlassCard(
      margin: EdgeInsets.zero,
      color: cardColor,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ListTile(
        leading: const SettingsIconBadge(
          icon: SolarIconsBold.logout_2,
          color: Color(0xffe05a52),
        ),
        title: const Text('关闭窗口时'),
        trailing: BubbleDropdown<String>(
          value: action,
          items: const [
            DropdownMenuItem(value: 'ask', child: Text('每次询问')),
            DropdownMenuItem(value: 'minimize', child: Text('隐藏到后台')),
            DropdownMenuItem(value: 'quit', child: Text('退出应用')),
          ],
          onChanged: (value) {
            _select(value);
          },
        ),
      ),
    );
  }
}
