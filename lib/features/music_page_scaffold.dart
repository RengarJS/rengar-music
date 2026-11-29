import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/features/mini_player.dart';

/// A secondary page with the shared mini player below its content.
class MusicPageScaffold extends StatelessWidget {
  const MusicPageScaffold({
    super.key,
    required this.music,
    required this.body,
    this.appBar,
    this.showPlayer = true,
  });

  final MusicController music;
  final Widget body;
  final PreferredSizeWidget? appBar;
  final bool showPlayer;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: music,
    builder: (context, _) => Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar:
          !showPlayer || (music.current == null && music.queue.isEmpty)
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MusicMiniPlayer(music: music),
              ),
            ),
    ),
  );
}
