part of 'home.dart';

/// Window controls live above the Navigator. The page owns its scrolling content.
class DefaultLayout extends StatelessWidget {
  const DefaultLayout({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
