import 'package:rengar_music/core/app_glass.dart';

import 'dart:async';

import 'package:material_ui/material_ui.dart';

class GlobalNotificationController extends ChangeNotifier {
  String? message;
  bool inProgress = false;
  bool atBottom = false;
  String? actionLabel;
  VoidCallback? _action;
  Timer? _timer;

  void showProgress(String text) {
    _timer?.cancel();
    message = text;
    inProgress = true;
    atBottom = false;
    actionLabel = null;
    _action = null;
    notifyListeners();
  }

  void showMessage(
    String text, {
    bool bottom = false,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    _timer?.cancel();
    message = text;
    inProgress = false;
    atBottom = bottom;
    this.actionLabel = actionLabel;
    _action = onAction;
    notifyListeners();
    _timer = Timer(const Duration(seconds: 3), clear);
  }

  void performAction() {
    final action = _action;
    clear();
    action?.call();
  }

  void clearProgress() {
    if (inProgress) clear();
  }

  void clear() {
    _timer?.cancel();
    if (message == null) return;
    message = null;
    inProgress = false;
    atBottom = false;
    actionLabel = null;
    _action = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class GlobalNotifications extends InheritedWidget {
  const GlobalNotifications({
    super.key,
    required this.controller,
    required super.child,
  });

  final GlobalNotificationController controller;

  static GlobalNotificationController of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GlobalNotifications>()!
      .controller;

  static GlobalNotificationController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<GlobalNotifications>()
      ?.controller;

  @override
  bool updateShouldNotify(GlobalNotifications oldWidget) =>
      controller != oldWidget.controller;
}

class GlobalNotificationView extends StatelessWidget {
  const GlobalNotificationView({super.key, required this.controller});

  final GlobalNotificationController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final message = controller.message;
      if (message == null) return const SizedBox.shrink();
      final scheme = Theme.of(context).colorScheme;
      return Positioned(
        top: controller.atBottom
            ? null
            : MediaQuery.paddingOf(context).top + 12,
        bottom: controller.atBottom
            ? MediaQuery.paddingOf(context).bottom + 16
            : null,
        left: 24,
        right: 24,
        child: IgnorePointer(
          ignoring: controller.actionLabel == null,
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(24),
                elevation: 0,
                child: AppGlass(
                  tint: scheme.inverseSurface,
                  radius: 24,
                  panel: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 11,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (controller.inProgress) ...[
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.onInverseSurface,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Flexible(
                          child: Text(
                            message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: scheme.onInverseSurface),
                          ),
                        ),
                        if (controller.actionLabel != null) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: controller.performAction,
                            style:
                                TextButton.styleFrom(
                                  foregroundColor: scheme.inversePrimary,
                                  minimumSize: Size.zero,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ).copyWith(
                                  overlayColor: Theme.of(context)
                                      .textButtonTheme
                                      .style
                                      ?.overlayColor,
                                ),
                            child: Text(controller.actionLabel!),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
