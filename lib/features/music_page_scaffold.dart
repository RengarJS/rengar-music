import 'package:rengar_music/features/music_app_bar.dart';

import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';
import 'package:rengar_music/features/back_to_top.dart';

/// Allows secondary content to use the available page width.
class WidePageContent extends StatelessWidget {
  const WidePageContent({
    super.key,
    required this.wideLayout,
    required this.child,
  });

  final bool wideLayout;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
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

class FloatingPlayer extends StatefulWidget {
  const FloatingPlayer({
    super.key,
    required this.music,
    required this.visible,
    this.overNavigation = false,
    required this.wideLayout,
    required this.child,
  });

  final MusicController music;
  final bool visible;
  final bool overNavigation;
  final bool wideLayout;
  final Widget child;

  @override
  State<FloatingPlayer> createState() => _FloatingPlayerState();
}

class _FloatingPlayerState extends State<FloatingPlayer> {
  final _player = GlobalKey();
  double _height = 0;

  void _measure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _player.currentContext?.size?.height;
      if (mounted && height != null && height != _height) {
        setState(() => _height = height);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.visible && _player.currentContext == null) _measure();
    return Stack(
      fit: StackFit.expand,
      children: [
        PlayerInset(
          height: widget.visible
              ? _height
              : widget.overNavigation
              ? MediaQuery.paddingOf(context).bottom
              : 0,
          child: widget.overNavigation
              ? MediaQuery.removePadding(
                  context: context,
                  removeBottom: true,
                  child: widget.child,
                )
              : widget.child,
        ),
        if (widget.visible)
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: NotificationListener<SizeChangedLayoutNotification>(
              onNotification: (_) {
                _measure();
                return false;
              },
              child: SizeChangedLayoutNotifier(
                key: _player,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      0,
                      12,
                      widget.overNavigation ? 8 : 12,
                    ),
                    child: MusicMiniPlayer(
                      music: widget.music,
                      wideLayout: widget.wideLayout,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class MusicPageScaffold extends StatelessWidget {
  const MusicPageScaffold({
    super.key,
    required this.music,
    required this.body,
    this.appBar,
    this.showPlayer = true,
    this.wideLayout = false,
    this.messengerKey,
  });

  final MusicController music;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final bool showPlayer;
  final bool wideLayout;
  final GlobalKey<ScaffoldMessengerState>? messengerKey;

  @override
  Widget build(BuildContext context) => PageScaffoldMessenger(
    messengerKey: messengerKey,
    child: ListenableBuilder(
      listenable: music,
      builder: (context, _) => ValueListenableBuilder<bool>(
        valueListenable: playerSheetVisible,
        builder: (context, playerVisible, child) => Padding(
          padding: EdgeInsets.only(
            top: Platform.isMacOS && playerVisible ? 28 : 0,
          ),
          child: Scaffold(
            body: Builder(
              builder: (context) {
                final content = FloatingPlayer(
                  music: music,
                  visible:
                      showPlayer &&
                      (music.current != null || music.resolvingSong != null),
                  wideLayout: wideLayout,
                  child: BackToTop(child: body),
                );
                return appBar == null
                    ? content
                    : ScrollingPageBar(bar: appBar!, child: content);
              },
            ),
          ),
        ),
      ),
    ),
  );
}
