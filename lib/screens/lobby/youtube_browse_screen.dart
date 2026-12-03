import '../../models/song.dart';
import '../../widgets/video_actions.dart';
import '../../theme/insync_icons.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../widgets/insync_clay.dart';
import '../../core/api_client.dart';
import '../../core/api_exception.dart';
import '../../core/youtube_util.dart';
import '../../theme/app_colors.dart';
import '../../widgets/app_image.dart';
import '../../widgets/google_connect_gate.dart';
import '../../widgets/spinner.dart';
import 'watch_room_creator.dart';

/// Rave-style full-screen YouTube browse: Search (public, no sign-in
/// needed — same GET /youtube/search the old inline form used), Playlists
/// and Liked (need a connected Google account — see google_content_service
/// .dart and GET /youtube/playlists|liked). No "history" tab: YouTube's
/// API doesn't expose watch history to third parties at all, unlike
/// playlists/likes, so there's nothing to build there.
class YoutubeBrowseScreen extends StatefulWidget {
  final String visibility;
  final String? topic;
  // Room name + mic/song settings chosen in the lobby — see WatchRoomOptions.
  final WatchRoomOptions? options;

  /// When set, picking a video calls this instead of creating a room — the
  /// in-room "add to queue" path from the unified source picker (see
  /// SourcePickerBody in source_picker_screen.dart) reuses this same
  /// screen rather than duplicating YouTube search/playlists/liked.
  final void Function(Map<String, dynamic> item)? onSelectOverride;

  /// Voice, game and music rooms: YouTube Music — songs only, played as
  /// audio.
  final bool music;

  const YoutubeBrowseScreen(
      {super.key,
      required this.visibility,
      this.topic,
      this.options,
      this.onSelectOverride,
      this.music = false});

  @override
  State<YoutubeBrowseScreen> createState() => _YoutubeBrowseScreenState();
}

class _YoutubeBrowseScreenState extends State<YoutubeBrowseScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController =
      TabController(length: 3, vsync: this);
  bool _creatingRoom = false;

  void _selectVideo(Map<String, dynamic> item) {
    if (_creatingRoom) return;
    if (widget.onSelectOverride != null) {
      widget.onSelectOverride!(item);
      return;
    }
    setState(() => _creatingRoom = true);
    createWatchRoomAndEnter(
      context,
      sourceType: 'youtube',
      videoUrl:
          youtubeWatchUrl(item['videoId'], playlistId: item['playlistId']),
      visibility: widget.visibility,
      topic: widget.topic,
      options: widget.options,
      videoTitle: item['title'] as String?,
      videoThumbnail: item['thumbnail'] as String?,
    ).whenComplete(() {
      if (mounted) setState(() => _creatingRoom = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: InsyncPageTitle(widget.music ? 'YouTube Music' : 'YouTube'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(text: 'Search'),
            Tab(text: 'Playlists'),
            Tab(text: 'Liked')
          ],
        ),
      ),
      body: Stack(
        children: [
          TabBarView(
            controller: _tabController,
            children: [
              _SearchTab(onSelect: _selectVideo, music: widget.music),
              _PlaylistsTab(onSelect: _selectVideo),
              _VideoListTab(
                  endpoint: '/youtube/liked',
                  emptyLabel: 'No liked videos found.',
                  onSelect: _selectVideo),
            ],
          ),
          if (_creatingRoom)
            Container(
                color: Colors.black45,
                alignment: Alignment.center,
                child: const Spinner()),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }
}

// ---------- Search (public API key, no Google account needed) ----------
class _SearchTab extends StatefulWidget {
  final void Function(Map<String, dynamic> item) onSelect;
  final bool music;
  const _SearchTab({required this.onSelect, this.music = false});

  @override
  State<_SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<_SearchTab> {
  final _queryController = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  List<Map<String, dynamic>> _results = [];
  // Shown instead of a silently empty list — e.g. the backend's 503 when
  // YOUTUBE_API_KEY isn't set used to look exactly like "no results".
  String? _error;
  bool _searched = false;

  void _onChanged(String q) {
    _debounce?.cancel();
    final query = q.trim();
    if (query.isEmpty) {
      setState(() {
        _results = [];
        _error = null;
        _searched = false;
      });
      return;
    }
    // A pasted YouTube link picks that video directly — no search API call,
    // so watch rooms still work when search isn't configured. Requires
    // "youtu" so a plain 11-character search word isn't mistaken for an id.
    final pastedId = query.contains('youtu') ? extractYouTubeId(query) : null;
    if (pastedId != null) {
      setState(() {
        _results = [
          {
            'videoId': pastedId,
            'title': 'YouTube video',
            'channelTitle': 'Pasted link',
            'thumbnail': 'https://i.ytimg.com/vi/$pastedId/mqdefault.jpg',
          }
        ];
        _error = null;
        _searched = true;
      });
      _loadPastedTitle(pastedId);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(query));
  }

  // The real title for a pasted link, via /youtube/embed-size (YouTube
  // oEmbed — works without YOUTUBE_API_KEY). Best-effort: the tile keeps its
  // placeholder title if this fails, and ignores a stale answer if the
  // field has changed since.
  Future<void> _loadPastedTitle(String videoId) async {
    try {
      final data = await ApiClient.get('/youtube/embed-size?v=$videoId') as Map;
      final title = data['title'] as String?;
      if (!mounted || title == null || title.isEmpty) return;
      if (_results.length != 1 || _results.first['videoId'] != videoId) return;
      setState(() => _results = [
            {..._results.first, 'title': title, 'channelTitle': 'YouTube'}
          ]);
    } catch (_) {}
  }

  Future<void> _search(String q) async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final data = await ApiClient.get(
          '/youtube/search?q=${Uri.encodeQueryComponent(q)}${widget.music ? '&music=1' : ''}');
      if (!mounted) return;
      setState(() => _results = (data as List).cast<Map<String, dynamic>>());
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _results = [];
          _error = e.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _results = [];
          _error = 'Search failed — check your connection.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _searching = false;
          _searched = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _queryController,
            onChanged: _onChanged,
            autofocus: true,
            style: const TextStyle(color: AppColors.text),
            decoration: InputDecoration(
                hintText: widget.music
                    ? 'Search songs on YouTube Music…'
                    : 'Search YouTube for a video…'),
          ),
        ),
        if (_searching)
          const Padding(padding: EdgeInsets.all(8), child: Spinner(size: 18)),
        if (!_searching && _searched && _results.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '${_error ?? 'No videos found.'}\n'
              'Tip: you can also paste a YouTube link here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color:
                      _error != null ? AppColors.danger : AppColors.textFaint,
                  fontSize: 13),
            ),
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: _results
                .map((item) =>
                    _VideoTile(item: item, onTap: () => widget.onSelect(item)))
                .toList(),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _queryController.dispose();
    super.dispose();
  }
}

// ---------- Playlists (needs a connected Google account) ----------
class _PlaylistsTab extends StatefulWidget {
  final void Function(Map<String, dynamic> item) onSelect;
  const _PlaylistsTab({required this.onSelect});

  @override
  State<_PlaylistsTab> createState() => _PlaylistsTabState();
}

class _PlaylistsTabState extends State<_PlaylistsTab> {
  Map<String, dynamic>? _openPlaylist; // {id, title} once drilled in

  @override
  Widget build(BuildContext context) {
    if (_openPlaylist != null) {
      return Column(
        children: [
          ListTile(
            leading: const BackButtonIcon(),
            onTap: () => setState(() => _openPlaylist = null),
            title: Text(_openPlaylist!['title'] as String? ?? 'Playlist',
                style: const TextStyle(color: AppColors.text)),
          ),
          Expanded(
            child: _VideoListTab(
              key: ValueKey(_openPlaylist!['id']),
              endpoint: '/youtube/playlists/${_openPlaylist!['id']}/items',
              emptyLabel: 'This playlist is empty.',
              // Picked from a playlist: the list comes along for Autoplay.
              onSelect: (v) =>
                  widget.onSelect({...v, 'playlistId': _openPlaylist!['id']}),
            ),
          ),
        ],
      );
    }
    return GoogleConnectGate(
      child: _EntityList(
        endpoint: '/youtube/playlists',
        emptyLabel: 'No playlists found.',
        itemBuilder: (item) => _PlaylistTile(
            item: item, onTap: () => setState(() => _openPlaylist = item)),
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  const _PlaylistTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(8),
        decoration: insyncClay(radius: 22),
        child: Row(
          children: [
            Container(
              width: 64,
              height: 44,
              decoration: BoxDecoration(
                  color: AppColors.surface3,
                  border: Border.fromBorderSide(
                      BorderSide(color: AppColors.border, width: 0.8)),
                  borderRadius: BorderRadius.circular(8)),
              clipBehavior: Clip.antiAlias,
              child: item['thumbnail'] != null
                  ? AppImage(
                      source: item['thumbnail'] as String?, fit: BoxFit.cover)
                  : const Center(child: Text('🎵')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item['title'] as String? ?? '',
                      style:
                          const TextStyle(color: AppColors.text, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text('${item['itemCount'] ?? 0} videos',
                      style: const TextStyle(
                          color: AppColors.textFaint, fontSize: 11)),
                ],
              ),
            ),
            const InIcon(InIcons.chev, color: AppColors.textFaint),
          ],
        ),
      ),
    );
  }
}

// ---------- Liked videos (needs a connected Google account) ----------
class _VideoListTab extends StatelessWidget {
  final String endpoint;
  final String emptyLabel;
  final void Function(Map<String, dynamic> item) onSelect;
  const _VideoListTab(
      {super.key,
      required this.endpoint,
      required this.emptyLabel,
      required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return GoogleConnectGate(
      child: _EntityList(
        endpoint: endpoint,
        emptyLabel: emptyLabel,
        itemBuilder: (item) =>
            _VideoTile(item: item, onTap: () => onSelect(item)),
      ),
    );
  }
}

// ---------- Shared bits ----------

/// Generic "GET a list from `endpoint`, render each item via itemBuilder"
/// — shared by playlists and liked-videos, which only differ in endpoint
/// and how each row renders.
class _EntityList extends StatefulWidget {
  final String endpoint;
  final String emptyLabel;
  final Widget Function(Map<String, dynamic> item) itemBuilder;
  const _EntityList(
      {required this.endpoint,
      required this.emptyLabel,
      required this.itemBuilder});

  @override
  State<_EntityList> createState() => _EntityListState();
}

class _EntityListState extends State<_EntityList> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiClient.get(widget.endpoint);
      if (!mounted) return;
      setState(() => _items = (data as List).cast<Map<String, dynamic>>());
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: Spinner());
    if (_error != null) {
      return Center(
          child:
              Text(_error!, style: const TextStyle(color: AppColors.danger)));
    }
    if (_items.isEmpty) {
      return Center(
          child: Text(widget.emptyLabel,
              style: const TextStyle(color: AppColors.textFaint)));
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: _items.map(widget.itemBuilder).toList(),
    );
  }
}

class _VideoTile extends StatelessWidget {
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  const _VideoTile({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: item['videoId'] == null
          ? null
          : () => showVideoActions(
              context,
              Song(
                  videoId: item['videoId'] as String?,
                  title: item['title'] as String?,
                  thumbnail: item['thumbnail'] as String?)),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(8),
        decoration: insyncClay(radius: 22),
        child: Row(
          children: [
            Container(
              width: 64,
              height: 44,
              decoration: BoxDecoration(
                  color: AppColors.surface3,
                  border: Border.fromBorderSide(
                      BorderSide(color: AppColors.border, width: 0.8)),
                  borderRadius: BorderRadius.circular(8)),
              clipBehavior: Clip.antiAlias,
              child: item['thumbnail'] != null
                  ? AppImage(
                      source: item['thumbnail'] as String?, fit: BoxFit.cover)
                  : const Center(child: Text('📺')),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item['title'] as String? ?? '',
                      style:
                          const TextStyle(color: AppColors.text, fontSize: 13),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  if (item['channelTitle'] != null)
                    Text(item['channelTitle'] as String,
                        style: const TextStyle(
                            color: AppColors.textFaint, fontSize: 11)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
