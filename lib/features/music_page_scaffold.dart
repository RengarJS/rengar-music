import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';

/// Limits secondary content on large screens while keeping it near the left edge.
class WidePageContent extends StatelessWidget {
  const WidePageContent({
    super.key,
    required this.wideLayout,
    required this.child,
  });

  final bool wideLayout;
  final Widget child;

  @override
  Widget build(BuildContext context) => wideLayout
      ? Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: child,
          ),
        )
      : child;
}

/// Keeps notifications on the page where they were created.
class PageScaffoldMessenger extends StatefulWidget {
  const PageScaffoldMessenger({
    super.key,
    required this.child,
    this.messengerKey,
  });

  final Widget child;
  final GlobalKey<ScaffoldMessengerState>? messengerKey;

  @override
  State<PageScaffoldMessenger> createState() => _PageScaffoldMessengerState();
}

class _PageScaffoldMessengerState extends State<PageScaffoldMessenger> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !route.isCurrent) {
          final messenger = (widget.messengerKey ?? _messengerKey).currentState;
          messenger?.clearSnackBars();
          messenger?.removeCurrentSnackBar();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
    key: widget.messengerKey ?? _messengerKey,
    child: widget.child,
  );
}

/// A secondary page with the shared mini player below its content.
class MusicPageScaffold extends StatelessWidget {
  const MusicPageScaffold({
    super.key,
    required this.music,
    required this.body,
    this.appBar,
    this.showPlayer = true,
    this.wideLayout = false,
  });

  final MusicController music;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final bool showPlayer;
  final bool wideLayout;

  @override
  Widget build(BuildContext context) => PageScaffoldMessenger(
    child: ListenableBuilder(
      listenable: music,
      builder: (context, _) => ValueListenableBuilder<bool>(
        valueListenable: playerSheetVisible,
        builder: (context, playerVisible, child) => Padding(
          padding: EdgeInsets.only(
            top: Platform.isMacOS && playerVisible ? 28 : 0,
          ),
          child: Scaffold(
            appBar: appBar,
            body: body,
            bottomNavigationBar:
                !showPlayer ||
                    (music.current == null && music.resolvingSong == null)
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: MusicMiniPlayer(
                        music: music,
                        wideLayout: wideLayout,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    ),
  );
}
