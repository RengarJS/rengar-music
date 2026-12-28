import 'dart:async';

import 'package:material_ui/material_ui.dart';

class _Visit {
  _Visit({this.restore, this.createRoute, this.route, this.owner});

  VoidCallback? restore;
  final Route<dynamic> Function()? createRoute;
  Route<dynamic>? route;
  final _Visit? owner;
}

/// Tracks desktop page routes and the home sections that share a route.
class DesktopNavigation extends NavigatorObserver with ChangeNotifier {
  final _visits = [_Visit()];
  final _routes = <Route<dynamic>>[];
  int _index = 0;
  bool _replaying = false;
  bool _notificationPending = false;
  bool _disposed = false;

  final _titles = <Route<dynamic>, String>{};

  String? get pageTitle {
    for (final route in _routes.reversed) {
      if (route is PageRoute) return _titles[route];
    }
    return null;
  }

  // Only a Navigator connected to the desktop window can replace a page bar.
  static bool useWindowTitle(BuildContext context, String title) {
    final route = ModalRoute.of(context);
    if (route is! PageRoute) return false;
    final observers = Navigator.of(context).widget.observers;
    for (final owner in observers.whereType<DesktopNavigation>()) {
      if (!owner._routes.contains(route)) continue;
      if (owner._titles[route] != title) {
        owner._titles[route] = title;
        owner._changed();
      }
      return true;
    }
    return false;
  }

  Widget? _discoverySearch;
  Widget? get discoverySearch =>
      _routes.length == 1 || pageTitle != null ? _discoverySearch : null;

  set discoverySearch(Widget? value) {
    if (_discoverySearch == value) return;
    _discoverySearch = value;
    _changed();
  }

  bool get _available =>
      _routes.isNotEmpty &&
      (_routes.last == _routes.first ||
          (_visits[_index].route ?? _visits[_index].owner?.route) ==
              _routes.last);
  bool get canGoBack => _available && _index > 0;
  bool get canGoForward => _available && _index + 1 < _visits.length;

  void _changed() {
    if (_notificationPending || _disposed) return;
    _notificationPending = true;
    scheduleMicrotask(() {
      _notificationPending = false;
      if (!_disposed) notifyListeners();
    });
  }

  void _append(_Visit visit) {
    _visits.removeRange(_index + 1, _visits.length);
    _visits.add(visit);
    _index++;
    _changed();
  }

  void visitHome(VoidCallback previous, VoidCallback next) {
    if (!_available || _routes.length != 1) return;
    _visits[_index].restore ??= previous;
    _append(_Visit(restore: next));
  }

  void visitWithinPage(VoidCallback previous, VoidCallback next) {
    if (!_available || _routes.length < 2) return;
    final current = _visits[_index];
    final owner = current.route != null ? current : current.owner;
    if (owner == null) return;
    current.restore ??= previous;
    _append(_Visit(restore: next, owner: owner));
  }

  Route<dynamic> Function() _recreate(MaterialPageRoute<dynamic> route) {
    final builder = route.builder;
    final settings = route.settings;
    final maintainState = route.maintainState;
    final fullscreenDialog = route.fullscreenDialog;
    final allowSnapshotting = route.allowSnapshotting;
    return () => MaterialPageRoute<dynamic>(
      builder: builder,
      settings: settings,
      maintainState: maintainState,
      fullscreenDialog: fullscreenDialog,
      allowSnapshotting: allowSnapshotting,
    );
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    if (previousRoute != null && route is MaterialPageRoute) {
      if (_replaying) {
        _visits[_index].route = route;
      } else {
        _append(_Visit(route: route, createRoute: _recreate(route)));
      }
    }
    _changed();
  }

  void _remove(Route<dynamic> route) {
    _titles.remove(route);
    _routes.remove(route);
    final index = _visits.indexWhere((visit) => visit.route == route);
    if (index >= 0) {
      _visits[index].route = null;
      if (index <= _index) _index = index - 1;
    }
    _changed();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null) _remove(oldRoute);
    if (newRoute != null) didPush(newRoute, null);
  }

  void back() {
    if (!canGoBack) return;
    if (_visits[_index].route != null) {
      navigator?.maybePop();
    } else {
      _index--;
      _visits[_index].restore?.call();
      _changed();
    }
  }

  void forward() {
    if (!canGoForward) return;
    final visit = _visits[++_index];
    if (visit.createRoute != null) {
      _replaying = true;
      try {
        navigator?.push(visit.createRoute!());
      } finally {
        _replaying = false;
      }
    } else {
      visit.restore?.call();
    }
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class DesktopNavigationScope extends InheritedWidget {
  const DesktopNavigationScope({
    super.key,
    required this.navigation,
    required super.child,
  });

  final DesktopNavigation navigation;

  static DesktopNavigation? maybeOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<DesktopNavigationScope>()
      ?.navigation;

  @override
  bool updateShouldNotify(DesktopNavigationScope oldWidget) =>
      navigation != oldWidget.navigation;
}
