import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rengar_music/core/device_info.dart';

/// Routes pushed above MusicHome share its sidebar actions.
class PageNavigation {
  Widget Function(BuildContext, Widget)? wrap;
}

final pageNavigationProvider = Provider((ref) => PageNavigation());

MaterialPageRoute<void> desktopNavbarRoute({required WidgetBuilder builder}) =>
    MaterialPageRoute<void>(
      builder: (context) => Consumer(
        builder: (context, ref, child) {
          if (!ref.watch(deviceInfoProvider).isPc) return child!;
          final wrap = ref.watch(pageNavigationProvider).wrap;
          return wrap?.call(context, child!) ?? child!;
        },
        child: Builder(builder: builder),
      ),
    );
