import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/smart_play_song.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import '../../theme/app_colors.dart';
import '../../theme/insync_icons.dart';
import '../../widgets/video_actions.dart';
import '../../widgets/yt_lists.dart';
import 'popcorn_recap.dart';

/// Your profile's Popcorn tab (Dec 2026, premium look): shortcuts, History,
/// Playlists (Liked first, stacked covers, + New), Watch later and Watch
/// again. Hold any video for its menu; View all opens the full lists.
class PopcornTab extends StatelessWidget {
  final List<Song> history;
  final List<Song> liked;
  final List<Playlist> playlists;
  final List<Song> watchLater;
  final void Function(Playlist p) onOpenPlaylist;
  final void Function(Playlist p) onEditPlaylist;
  final VoidCallback onOpenLiked;
  final Future<void> Function(String name) onCreatePlaylist;
  final VoidCallback onChanged;

  const PopcornTab({
    super.key,
    required this.history,
    required this.liked,
    required this.playlists,
    required this.watchLater,
    required this.onOpenPlaylist,
    required this.onEditPlaylist,
    required this.onOpenLiked,
    required this.onCreatePlaylist,
    required this.onChanged,
  });

  List<Song> get _again {
    final list = history.where((s) => s.watchCount > 1).toList()
      ..sort((a, b) => b.watchCount.compareTo(a.watchCount));
    return list.take(12).toList();
  }

  @override
  Widget build(BuildContext context) {
    void push(Widget w) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    final again = _again;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        const RecapBanner(),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _shortcut(
                InIcons.repeat,
                'History',
                () => push(
                    _HistoryAllScreen(history: history, onChanged: onChanged))),
            _shortcut(InIcons.heart, 'Liked', onOpenLiked),
            _shortcut(
                InIcons.queue,
                'Playlists',
                () => push(_PlaylistsAllScreen(
                    liked: liked,
                    playlists: playlists,
                    onOpenLiked: onOpenLiked,
                    onOpen: onOpenPlaylist,
                    onEdit: onEditPlaylist,
                    onCreate: onCreatePlaylist))),
            _shortcut(
                InIcons.hourglass,
                'Watch later',
                () => push(_SongListScreen(
                    title: 'Watch later',
                    songs: watchLater,
                    removePath: '/watch-later',
                    onChanged: onChanged))),
          ]),
        ),
        _header(
            'History',
            history.isEmpty
                ? null
                : () => push(
                    _HistoryAllScreen(history: history, onChanged: onChanged))),
        if (history.isEmpty)
          _empty('Videos and songs you play show up here.')
        else
          _videoRow(
              context, history.take(12).toList(), (s) => _ago(s.watchedAt),
              progress: true),
        _header(
            'Playlists',
            () => push(_PlaylistsAllScreen(
                liked: liked,
                playlists: playlists,
                onOpenLiked: onOpenLiked,
                onOpen: onOpenPlaylist,
                onEdit: onEditPlaylist,
                onCreate: onCreatePlaylist))),
        SizedBox(
          height: 140 + 36 * MediaQuery.textScalerOf(context).scale(1),
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _likedCard(onOpenLiked, liked.length),
            for (final p in playlists)
              _PlaylistStack(
                  playlist: p,
                  onTap: () => onOpenPlaylist(p),
                  onLongPress: () => onEditPlaylist(p)),
            _NewPlaylistCard(onCreate: onCreatePlaylist),
          ]),
        ),
        if (watchLater.isNotEmpty) ...[
          _header(
              'Watch later',
              () => push(_SongListScreen(
                  title: 'Watch later',
                  songs: watchLater,
                  removePath: '/watch-later',
                  onChanged: onChanged))),
          _videoRow(context, watchLater.take(12).toList(), (_) => 'Saved'),
        ],
        if (again.isNotEmpty) ...[
          _header('Watch again', null),
          _videoRow(context, again, (s) => 'Played ${s.watchCount} times'),
        ],
      ],
    );
  }

  Widget _shortcut(InIconData icon, String label, VoidCallback onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: Colors.black,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: const BorderSide(color: Colors.white)),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                InIcon(icon, size: 16, color: Colors.white),
                const SizedBox(width: 6),
                Text(label,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      );

  Widget _header(String title, VoidCallback? viewAll) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 20, 0, 10),
        child: Row(children: [
          Text(title,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800)),
          const Spacer(),
          if (viewAll != null)
            OutlinedButton(
              onPressed: viewAll,
              style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white),
                  shape: const StadiumBorder(),
                  visualDensity: VisualDensity.compact),
              child: const Text('View all',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ]),
      );

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: const TextStyle(color: Colors.white)),
      );

  Widget _videoRow(
      BuildContext context, List<Song> songs, String Function(Song) sub,
      {bool progress = false}) {
    // Thumbnail plus two lines of title and one of detail, at any text size.
    final ts = MediaQuery.textScalerOf(context).scale(1);
    return SizedBox(
      height: 96 + 58 * ts,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: songs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final s = songs[i];
          return GestureDetector(
            onTap: () {
              final pick = PopcornPickScope.of(context)?.onPick;
              pick != null ? pick(s) : playSongSmart(context, s);
            },
            onLongPress: () =>
                showVideoActions(context, s, onChanged: onChanged),
            child: SizedBox(
              width: 152,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: YtThumb(src: s.thumbnail, width: 152),
                    ),
                    const SizedBox(height: 6),
                    Text(s.title ?? 'Untitled',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.25)),
                    Text(sub(s),
                        maxLines: 1,
                        style:
                            const TextStyle(color: Colors.white, fontSize: 11)),
                  ]),
            ),
          );
        },
      ),
    );
  }

  Widget _likedCard(VoidCallback onTap, int count) => Padding(
        padding: const EdgeInsets.only(right: 12),
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 132,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Stacked(
                back: const [Color(0xFF5A0716), Color(0xFF9E0E22)],
                count: count,
                child: Container(
                  decoration: const BoxDecoration(
                      gradient: LinearGradient(
                          colors: [AppColors.primary, Color(0xFF5A0716)])),
                  alignment: Alignment.center,
                  child: const InIcon(InIcons.heart,
                      size: 40, color: Colors.white, filled: true),
                ),
              ),
              const SizedBox(height: 6),
              const Text('Liked',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
              const Text('Auto playlist',
                  style: TextStyle(color: Colors.white, fontSize: 11)),
            ]),
          ),
        ),
      );
}

String _ago(DateTime? t) {
  if (t == null) return '';
  final d = DateTime.now().difference(t.toLocal());
  if (d.inDays == 0) return 'Today';
  if (d.inDays == 1) return 'Yesterday';
  if (d.inDays < 7) return '${d.inDays} days ago';
  return '${(d.inDays / 7).floor()} wk ago';
}

/// A playlist cover with two layers peeking out behind it.
class _Stacked extends StatelessWidget {
  final Widget child;
  final List<Color> back;
  final int count;
  const _Stacked(
      {required this.child,
      this.back = const [Color(0xFF3A3A3A), Color(0xFF5A5A5A)],
      required this.count});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 132,
        height: 128,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
              left: 10,
              right: 10,
              top: 0,
              height: 14,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: back[0],
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(10))))),
          Positioned(
              left: 5,
              right: 5,
              top: 4,
              height: 14,
              child: DecoratedBox(
                  decoration: BoxDecoration(
                      color: back[1],
                      borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(10))))),
          Positioned.fill(
            top: 8,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(fit: StackFit.expand, children: [
                child,
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(5)),
                    child: Text('$count',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      );
}

class _PlaylistStack extends StatelessWidget {
  final Playlist playlist;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  const _PlaylistStack(
      {required this.playlist, required this.onTap, required this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final thumb = playlist.songs
        .map((s) => s.thumbnail)
        .firstWhere((t) => t != null && t.isNotEmpty, orElse: () => null);
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: 132,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Stacked(
              count: playlist.songs.length,
              child: thumb == null
                  ? Container(
                      color: const Color(0xFF3A0A12),
                      alignment: Alignment.center,
                      child: const InIcon(InIcons.queue,
                          size: 30, color: Colors.white))
                  : YtThumb(src: thumb, width: 132),
            ),
            const SizedBox(height: 6),
            Text(playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700)),
            Row(children: [
              if (playlist.isShared) ...[
                const InIcon(InIcons.users, size: 12, color: Colors.white),
                const SizedBox(width: 4),
              ],
              Expanded(
                child: Text(playlist.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 11)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _NewPlaylistCard extends StatelessWidget {
  final Future<void> Function(String name) onCreate;
  const _NewPlaylistCard({required this.onCreate});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () async {
          final c = TextEditingController();
          final name = await showDialog<String>(
            context: context,
            builder: (d) => AlertDialog(
              backgroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Colors.white)),
              title: const Text('New playlist',
                  style: TextStyle(color: Colors.white)),
              content: TextField(
                  controller: c,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(hintText: 'Name')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.of(d).pop(),
                    child: const Text('Cancel',
                        style: TextStyle(color: Colors.white))),
                TextButton(
                    onPressed: () => Navigator.of(d).pop(c.text.trim()),
                    child: const Text('Create',
                        style: TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700))),
              ],
            ),
          );
          if (name != null && name.isNotEmpty) await onCreate(name);
        },
        child: SizedBox(
          width: 132,
          child: Column(children: [
            Container(
              height: 120,
              margin: const EdgeInsets.only(top: 8),
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white, width: 1.2)),
              alignment: Alignment.center,
              child: const Column(mainAxisSize: MainAxisSize.min, children: [
                InIcon(InIcons.plus, size: 24, color: Colors.white),
                SizedBox(height: 6),
                Text('New playlist',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700)),
              ]),
            ),
          ]),
        ),
      );
}

/// History · View all: search, Songs/Videos filter, grouped by day.
class _HistoryAllScreen extends StatefulWidget {
  final List<Song> history;
  final VoidCallback onChanged;
  const _HistoryAllScreen({required this.history, required this.onChanged});

  @override
  State<_HistoryAllScreen> createState() => _HistoryAllScreenState();
}

class _HistoryAllScreenState extends State<_HistoryAllScreen> {
  String _q = '';
  String _kind = 'all';
  late List<Song> _all = [...widget.history];

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: Colors.black,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Colors.white)),
        title: const Text('Clear your history?',
            style: TextStyle(color: Colors.white)),
        content: const Text('This can’t be undone.',
            style: TextStyle(color: Colors.white)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(d).pop(false),
              child:
                  const Text('Cancel', style: TextStyle(color: Colors.white))),
          TextButton(
              onPressed: () => Navigator.of(d).pop(true),
              child: const Text('Clear',
                  style: TextStyle(
                      color: AppColors.primary, fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiClient.delete('/song-history');
      setState(() => _all = []);
      widget.onChanged();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final shown = _all.where((s) {
      if (_kind == 'songs' && !s.music) return false;
      if (_kind == 'videos' && s.music) return false;
      return _q.isEmpty ||
          (s.title ?? '').toLowerCase().contains(_q.toLowerCase());
    }).toList();
    final groups = <String, List<Song>>{};
    for (final s in shown) {
      groups.putIfAbsent(_day(s.watchedAt), () => []).add(s);
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('History'),
        actions: [
          if (_all.isNotEmpty)
            TextButton(
                onPressed: _clear,
                child: const Text('Clear all',
                    style: TextStyle(color: Colors.white))),
        ],
      ),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
          children: [
            TextField(
              onChanged: (v) => setState(() => _q = v.trim()),
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'Search your history',
                isDense: true,
                filled: true,
                fillColor: Colors.black,
                prefixIcon: const Padding(
                  padding: EdgeInsets.all(10),
                  child: InIcon(InIcons.search, size: 18, color: Colors.white),
                ),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(99),
                    borderSide: const BorderSide(color: Colors.white)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(99),
                    borderSide: const BorderSide(color: Colors.white)),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              for (final (id, label) in const [
                ('all', 'All'),
                ('songs', 'Songs'),
                ('videos', 'Videos')
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: _kind == id,
                    showCheckmark: false,
                    selectedColor: Colors.white,
                    backgroundColor: Colors.black,
                    side: const BorderSide(color: Colors.white),
                    labelStyle: TextStyle(
                        color: _kind == id ? Colors.black : Colors.white,
                        fontWeight: FontWeight.w700),
                    onSelected: (_) => setState(() => _kind = id),
                  ),
                ),
            ]),
            if (shown.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(
                    child: Text('Nothing here',
                        style: TextStyle(color: Colors.white))),
              ),
            for (final e in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
                child: Text(e.key,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800)),
              ),
              for (final s in e.value) _songRow(context, s, widget.onChanged),
            ],
          ]),
    );
  }

  static String _day(DateTime? t) {
    if (t == null) return 'Earlier';
    final d = DateTime.now().difference(t.toLocal()).inDays;
    if (d == 0) return 'Today';
    if (d == 1) return 'Yesterday';
    if (d < 7) return 'This week';
    return 'Earlier';
  }
}

Widget _songRow(BuildContext context, Song s, VoidCallback onChanged,
        {Widget? trailing}) =>
    InkWell(
      onTap: () {
        final pick = PopcornPickScope.of(context)?.onPick;
        pick != null ? pick(s) : playSongSmart(context, s);
      },
      onLongPress: () => showVideoActions(context, s, onChanged: onChanged),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: YtThumb(src: s.thumbnail, width: 112)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(s.title ?? 'Untitled',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    height: 1.3)),
          ),
          trailing ??
              IconButton(
                tooltip: 'More',
                onPressed: () =>
                    showVideoActions(context, s, onChanged: onChanged),
                icon: const InIcon(InIcons.more, size: 18, color: Colors.white),
              ),
        ]),
      ),
    );

/// A plain list of videos (Watch later), each removable.
class _SongListScreen extends StatefulWidget {
  final String title;
  final List<Song> songs;
  final String removePath;
  final VoidCallback onChanged;
  const _SongListScreen(
      {required this.title,
      required this.songs,
      required this.removePath,
      required this.onChanged});

  @override
  State<_SongListScreen> createState() => _SongListScreenState();
}

class _SongListScreenState extends State<_SongListScreen> {
  late final List<Song> _songs = [...widget.songs];

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(widget.title)),
        body: _songs.isEmpty
            ? const Center(
                child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                    'Hold any video and choose Watch later to save it here.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white)),
              ))
            : ListView(padding: const EdgeInsets.all(14), children: [
                for (final s in [..._songs])
                  _songRow(context, s, widget.onChanged,
                      trailing: IconButton(
                        tooltip: 'Remove',
                        onPressed: () async {
                          setState(() => _songs.remove(s));
                          await ApiClient.delete(widget.removePath,
                                  body: {'videoUrl': s.videoUrl})
                              .catchError((_) => null);
                          widget.onChanged();
                        },
                        icon: const InIcon(InIcons.close,
                            size: 16, color: Colors.white),
                      )),
              ]),
      );
}

/// Playlists · View all: a two-column grid, Liked first, sortable.
class _PlaylistsAllScreen extends StatefulWidget {
  final List<Song> liked;
  final List<Playlist> playlists;
  final VoidCallback onOpenLiked;
  final void Function(Playlist p) onOpen;
  final void Function(Playlist p) onEdit;
  final Future<void> Function(String name) onCreate;
  const _PlaylistsAllScreen(
      {required this.liked,
      required this.playlists,
      required this.onOpenLiked,
      required this.onOpen,
      required this.onEdit,
      required this.onCreate});

  @override
  State<_PlaylistsAllScreen> createState() => _PlaylistsAllScreenState();
}

class _PlaylistsAllScreenState extends State<_PlaylistsAllScreen> {
  String _sort = 'recent';

  @override
  Widget build(BuildContext context) {
    final list = [...widget.playlists];
    if (_sort == 'az') {
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else if (_sort == 'most') {
      list.sort((a, b) => b.songs.length.compareTo(a.songs.length));
    } else {
      list.setAll(0, list.reversed.toList());
    }
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Playlists'),
        actions: [
          PopupMenuButton<String>(
            color: Colors.black,
            initialValue: _sort,
            onSelected: (v) => setState(() => _sort = v),
            icon: const InIcon(InIcons.tune, color: Colors.white),
            itemBuilder: (_) => const [
              PopupMenuItem(
                  value: 'recent',
                  child: Text('Recently added',
                      style: TextStyle(color: Colors.white))),
              PopupMenuItem(
                  value: 'az',
                  child: Text('A–Z', style: TextStyle(color: Colors.white))),
              PopupMenuItem(
                  value: 'most',
                  child: Text('Most songs',
                      style: TextStyle(color: Colors.white))),
            ],
          ),
        ],
      ),
      body: GridView.count(
        crossAxisCount: 2,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        mainAxisSpacing: 14,
        crossAxisSpacing: 12,
        childAspectRatio: 0.78,
        children: [
          _NewPlaylistCard(onCreate: widget.onCreate),
          PopcornTab(
            history: const [],
            liked: widget.liked,
            playlists: const [],
            watchLater: const [],
            onOpenPlaylist: (_) {},
            onEditPlaylist: (_) {},
            onOpenLiked: widget.onOpenLiked,
            onCreatePlaylist: widget.onCreate,
            onChanged: () {},
          )._likedCard(widget.onOpenLiked, widget.liked.length),
          for (final p in list)
            _PlaylistStack(
                playlist: p,
                onTap: () => widget.onOpen(p),
                onLongPress: () => widget.onEdit(p)),
        ],
      ),
    );
  }
}

/// In a lobby, the same Popcorn screens pick instead of play: tapping a
/// video hands it to [onPick] (add to the queue) — Dec 2026.
class PopcornPickScope extends InheritedWidget {
  final void Function(Song s) onPick;
  const PopcornPickScope(
      {super.key, required this.onPick, required super.child});

  static PopcornPickScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PopcornPickScope>();

  @override
  bool updateShouldNotify(PopcornPickScope old) => false;
}

/// The lobby's History, Liked, Playlists and Watch later: your profile's
/// Popcorn screens, where a tap queues the video. [onPick] gets one video,
/// [onPickAll] a whole list (Play all / Shuffle). Picking goes back to
/// where the library was opened from first.
bool _libraryOpening = false;

Future<void> openPopcornLibrary(
  BuildContext context, {
  required String section, // history | liked | playlists | watchLater
  required void Function(Song s) onPick,
  void Function(List<Song> songs)? onPickAll,
  bool music = false,
}) async {
  final navigator = Navigator.of(context);
  final base = ModalRoute.of(context);
  // Back to where the library was opened from (never past it).
  void back() {
    if (base != null && base.isActive) {
      navigator.popUntil((r) => r == base || r.isFirst);
    }
  }

  void pick(Song s) {
    back();
    onPick(s);
  }

  final pickAll = onPickAll == null
      ? null
      : (List<Song> songs) {
          back();
          onPickAll(songs);
        };
  Widget scope(Widget w) => PopcornPickScope(onPick: pick, child: w);
  Future<List<Song>> songs(String path) async {
    try {
      return ((await ApiClient.get(path)) as List)
          .map((e) => Song.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Widget playlistScreen(Playlist p, {bool heart = false}) => YtPlaylistScreen(
      playlist: p, heart: heart, onAdd: pick, onAddAll: pickAll);

  void push(Widget w) =>
      navigator.push(MaterialPageRoute(builder: (_) => scope(w)));

  // Opens right away with a spinner (the server can take a while to wake),
  // then shows the screen; tapping again meanwhile doesn't open a second.
  if (_libraryOpening) return;
  _libraryOpening = true;
  final title = switch (section) {
    'history' => 'History',
    'liked' => 'Liked',
    'watchLater' => 'Watch later',
    _ => 'Playlists',
  };
  final loaded = Completer<Widget>();
  navigator.push(MaterialPageRoute(
    builder: (_) => scope(FutureBuilder<Widget>(
      future: loaded.future,
      builder: (context, snap) =>
          snap.data ??
          Scaffold(
            backgroundColor: Colors.black,
            appBar: AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: Text(title)),
            body: const Center(
                child: CircularProgressIndicator(color: AppColors.primary)),
          ),
    )),
  ));
  try {
    loaded.complete(await _libraryScreen(section,
        songs: songs,
        music: music,
        playlistScreen: playlistScreen,
        push: push));
  } finally {
    _libraryOpening = false;
  }
}

Future<Widget> _libraryScreen(
  String section, {
  required Future<List<Song>> Function(String path) songs,
  required bool music,
  required Widget Function(Playlist p, {bool heart}) playlistScreen,
  required void Function(Widget w) push,
}) async {
  switch (section) {
    case 'history':
      return _HistoryAllScreen(
          history: await songs('/song-history'), onChanged: () {});
    case 'watchLater':
      return _SongListScreen(
          title: 'Watch later',
          songs: await songs('/watch-later'),
          removePath: '/watch-later',
          onChanged: () {});
    case 'liked':
      return playlistScreen(
          Playlist(
              id: 'liked', name: 'Liked', songs: await songs('/liked-songs')),
          heart: true);
    default:
      final liked = await songs('/liked-songs');
      List<Playlist> lists = [];
      try {
        lists =
            ((await ApiClient.get(music ? '/playlists?music=1' : '/playlists'))
                    as List)
                .map((e) => Playlist.fromJson(e as Map<String, dynamic>))
                .toList();
      } catch (_) {}
      return _PlaylistsAllScreen(
        liked: liked,
        playlists: lists,
        onOpenLiked: () => push(playlistScreen(
            Playlist(id: 'liked', name: 'Liked', songs: liked),
            heart: true)),
        onOpen: (p) => push(playlistScreen(p)),
        onEdit: (_) {},
        onCreate: (name) async {
          await ApiClient.post('/playlists', body: {'name': name})
              .catchError((_) => null);
        },
      );
  }
}
