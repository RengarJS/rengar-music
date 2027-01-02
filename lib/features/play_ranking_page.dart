import 'package:rengar_music/core/app_glass.dart';
import 'package:rengar_music/core/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/features/player_inset.dart';
import 'package:solar_icons/solar_icons.dart';
import 'package:rengar_music/features/music_app_bar.dart';
import 'package:rengar_music/core/music.dart';
import 'package:rengar_music/core/portal.dart';
import 'package:rengar_music/features/portal_login.dart';
import 'package:rengar_music/features/queue_sheet.dart';
import 'package:rengar_music/features/recommendations.dart';
import 'package:rengar_music/features/song_item.dart';
import 'package:rengar_music/features/widgets/state_views.dart';

/// A personal chart based on locally recorded playback starts.
class PlayRankingPage extends StatelessWidget {
  const PlayRankingPage({
    super.key,
    required this.music,
    this.wideLayout = false,
  });

  final MusicController music;
  final bool wideLayout;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final loggedIn = Portal.isLoggedIn;
    final ranking = music.playRanking;
    final songs = ranking.map((entry) => entry.song).toList();
    return CustomScrollView(
      slivers: [
        const GlassSliverAppBar(title: '听歌排行'),
        if (!loggedIn)
          const SliverToBoxAdapter(
            child: PortalLoginPrompt(
              icon: SolarIconsOutline.ranking,
              title: '登录后查看听歌排行',
              subtitle: '登录账号后将云端统计你的播放次数与听歌排行。',
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${ranking.length} 首',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (songs.isNotEmpty)
                    GlassPlayAllButton(
                      onPressed: () => music.play(songs.first, songs: songs),
                    ),
                ],
              ),
            ),
          ),
          if (ranking.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyStateView(
                icon: SolarIconsOutline.ranking,
                title: '你的排行还在等待第一首歌',
                subtitle: '播放喜欢的音乐，慢慢留下你的聆听足迹',
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverLayoutBuilder(
                builder: (context, constraints) {
                  final columns = wideLayout && constraints.crossAxisExtent >= 760
                      ? 2
                      : 1;
                  Widget buildItem(int index) {
                    final entry = ranking[index];
                    final song = entry.song;
                    final silk = context.silk;
                    return Material(
                      color: Colors.transparent,
                      child: QueueSongTile(
                        music: music,
                        song: song,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 30,
                                child: Text(
                                  '${index + 1}'.padLeft(2, '0'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: index < 3
                                        ? silk.accentText
                                        : silk.label3,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 52,
                                height: 52,
                                child: Artwork(url: song.cover, radius: 10),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: SongDetails(song: song, showAlbum: true),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: silk.accentSoft,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${entry.count} 次',
                                  style: TextStyle(
                                    color: silk.accentText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return SliverList.builder(
                    itemCount: (ranking.length / columns).ceil(),
                    itemBuilder: (context, row) {
                      final index = row * columns;
                      if (columns == 1) return buildItem(index);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: buildItem(index)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: index + 1 < ranking.length
                                ? buildItem(index + 1)
                                : const SizedBox.shrink(),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
        const PlayerScrollEnd(),
      ],
    );
  }
}
