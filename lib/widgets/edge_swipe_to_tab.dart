import 'package:flutter/widgets.dart';

import '../screens/shell/app_shell.dart';

/// Swiping past the first or last page of a tab's own pages (Discover's
/// tabs, Chat's tabs) moves on to the bottom bar's tab before or after,
/// as one long row: … Popcorn · Discover (For you … Events) · Chat (Chats …).
class EdgeSwipeToTab extends StatefulWidget {
  final Widget child;
  /// Bottom-bar tab to open when swiping back past the first page.
  final int? before;
  /// Bottom-bar tab to open when swiping on past the last page.
  final int? after;
  const EdgeSwipeToTab({super.key, required this.child, this.before, this.after});

  @override
  State<EdgeSwipeToTab> createState() => _EdgeSwipeToTabState();
}

class _EdgeSwipeToTabState extends State<EdgeSwipeToTab> {
  double _pull = 0;
  bool _fired = false;

  bool _onNotification(ScrollNotification n) {
    if (n.metrics.axis != Axis.horizontal || n.depth != 0) return false;
    if (n is ScrollStartNotification) {
      _pull = 0;
      _fired = false;
    } else if (n is OverscrollNotification && n.dragDetails != null && !_fired) {
      _pull += n.overscroll;
      const enough = 48.0;
      final go = _pull > enough
          ? widget.after
          : _pull < -enough
              ? widget.before
              : null;
      if (go != null) {
        _fired = true;
        AppShell.tabRequest.value = go;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
        onNotification: _onNotification,
        child: widget.child,
      );
}
