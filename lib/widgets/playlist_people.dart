import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../core/auth_provider.dart';
import '../core/smart_play_song.dart';
import '../models/playlist.dart';
import '../screens/lobby/youtube_browse_screen.dart';
import '../theme/app_colors.dart';
import '../theme/insync_icons.dart';
import 'avatar.dart';
import 'insync_snack.dart';
import 'yt_lists.dart';

/// Collaborative playlists (Dec 2026): under a playlist's name, the people
/// in it, and a button to add friends (owner) or leave (a friend's).
class PlaylistPeople extends StatefulWidget {
  final Playlist playlist;
  final String? myName;
  final String? myAvatar;
  final VoidCallback onChanged;
  const PlaylistPeople(
      {super.key,
      required this.playlist,
      required this.onChanged,
      this.myName,
      this.myAvatar});

  @override
  State<PlaylistPeople> createState() => _PlaylistPeopleState();
}

class _PlaylistPeopleState extends State<PlaylistPeople> {
  late List<Map<String, dynamic>> _people = [...widget.playlist.collaborators];

  Playlist get p => widget.playlist;

  Future<void> _invite() async {
    final added = await pickFriends(context,
        title: 'Add friends to “${p.name}”',
        action: 'Add',
        exclude: {for (final c in _people) '${c['id']}'});
    if (added == null || added.isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await ApiClient.post('/playlists/${p.id}/collaborators',
          body: {'userIds': added}) as Map<String, dynamic>;
      setState(() => _people = ((res['collaborators'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList());
      messenger.showSnackBar(insyncSnackBar(
          content: Text((res['added'] as num? ?? 0) > 0
              ? 'Added — they can add videos now'
              : 'Only friends can be added')));
      widget.onChanged();
    } on ApiException catch (e) {
      messenger.showSnackBar(insyncSnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
          insyncSnackBar(content: const Text('Couldn’t add them. Try again.')));
    }
  }

  Future<void> _remove(Map<String, dynamic> person,
      {bool leaving = false}) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ApiClient.delete(
          '/playlists/${p.id}/collaborators/${person['id']}');
      widget.onChanged();
      if (leaving) {
        navigator.pop();
        messenger.showSnackBar(
            insyncSnackBar(content: Text('You left “${p.name}”')));
      } else {
        setState(() => _people.removeWhere((c) => c['id'] == person['id']));
      }
    } catch (_) {
      messenger.showSnackBar(
          insyncSnackBar(content: const Text('Couldn’t do that. Try again.')));
    }
  }

  Future<void> _showPeople() async {
    final everyone = [
      if (p.isOwner)
        {
          'id': 'me',
          'name': widget.myName ?? 'You',
          'avatarUrl': widget.myAvatar
        }
      else if (p.owner != null)
        p.owner!,
      ..._people,
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(
          side: BorderSide(color: Colors.white, width: 0.5),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('People in this playlist',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
            ),
          ),
          for (var i = 0; i < everyone.length; i++)
            ListTile(
              leading: Avatar(
                  src: everyone[i]['avatarUrl'] as String?,
                  name: everyone[i]['name'] as String?,
                  size: AvatarSize.sm),
              title: Text('${everyone[i]['name'] ?? ''}',
                  style: const TextStyle(color: Colors.white)),
              subtitle: Text(i == 0 ? 'Owner' : 'Can add videos',
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
              trailing: p.isOwner && i > 0
                  ? TextButton(
                      onPressed: () {
                        Navigator.of(sheet).pop();
                        _remove(everyone[i]);
                      },
                      child: const Text('Remove',
                          style: TextStyle(color: Colors.white)))
                  : null,
            ),
          if (!p.isOwner)
            ListTile(
              leading: const InIcon(InIcons.logout, color: Colors.white),
              title: const Text('Leave playlist',
                  style: TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.of(sheet).pop();
                final id = context.read<AuthProvider>().user?.id;
                if (id != null) _remove({'id': id}, leaving: true);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final faces = [
      if (!p.isOwner && p.owner != null) p.owner!,
      ..._people,
    ].take(4).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [
        if (faces.isNotEmpty)
          GestureDetector(
            onTap: _showPeople,
            child: SizedBox(
              width: 22.0 * faces.length + 10,
              height: 32,
              child: Stack(children: [
                for (var i = 0; i < faces.length; i++)
                  Positioned(
                    left: 22.0 * i,
                    child: Container(
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.black, width: 2)),
                      child: Avatar(
                          src: faces[i]['avatarUrl'] as String?,
                          name: faces[i]['name'] as String?,
                          size: AvatarSize.sm),
                    ),
                  ),
              ]),
            ),
          ),
        if (faces.isNotEmpty) const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            onTap: faces.isEmpty ? null : _showPeople,
            child: Text(
                p.isOwner
                    ? (_people.isEmpty
                        ? 'Only you can add videos'
                        : '${_people.length} friend${_people.length == 1 ? '' : 's'} can add videos')
                    : '${'${p.owner?['name'] ?? 'A friend'}'.split(' ').first}’s playlist · you can add videos',
                maxLines: 2,
                style: const TextStyle(color: Colors.white, fontSize: 12.5)),
          ),
        ),
        if (p.isOwner)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white),
                visualDensity: VisualDensity.compact),
            onPressed: _invite,
            icon: const InIcon(InIcons.useradd, size: 15, color: Colors.white),
            label: const Text('Add friends'),
          )
        else
          IconButton(
            tooltip: 'People',
            onPressed: _showPeople,
            icon: const InIcon(InIcons.more, size: 18, color: Colors.white),
          ),
      ]),
    );
  }
}

/// Pick friends (tick several). Returns their ids, or null if closed.
Future<List<String>?> pickFriends(BuildContext context,
    {required String title,
    String action = 'Done',
    Set<String> exclude = const {},
    Set<String> initial = const {}}) async {
  List<Map<String, dynamic>> friends = const [];
  try {
    friends = ((await ApiClient.get('/friends')) as List)
        .cast<Map<String, dynamic>>()
        .where((f) => !exclude.contains('${f['id']}'))
        .toList();
  } catch (_) {}
  if (!context.mounted) return null;
  final picked = <String>{...initial};
  return showModalBottomSheet<List<String>>(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        side: BorderSide(color: Colors.white, width: 0.5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, set) => ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
              child: Row(children: [
                Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact),
                  onPressed: picked.isEmpty
                      ? null
                      : () => Navigator.of(sheet).pop(picked.toList()),
                  child: Text(
                      picked.isEmpty ? action : '$action (${picked.length})'),
                ),
              ]),
            ),
            if (friends.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No friends to add yet',
                    style: TextStyle(color: Colors.white)),
              )
            else
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final f in friends)
                    CheckboxListTile(
                      value: picked.contains('${f['id']}'),
                      onChanged: (v) => set(() => v == true
                          ? picked.add('${f['id']}')
                          : picked.remove('${f['id']}')),
                      activeColor: AppColors.primary,
                      checkColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                      secondary: Avatar(
                          src: f['avatarUrl'] as String?,
                          name: f['name'] as String?,
                          size: AvatarSize.sm),
                      title: Text('${f['name'] ?? ''}',
                          style: const TextStyle(color: Colors.white)),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    ),
  );
}

/// Open one of your playlists (yours or a friend's you're in) by id — from
/// the "added you to a playlist" notification.
Future<void> openPlaylistById(BuildContext context, String id) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  Playlist? p;
  try {
    final list = (await ApiClient.get('/playlists') as List)
        .map((e) => Playlist.fromJson(e as Map<String, dynamic>));
    p = list.where((x) => x.id == id).firstOrNull;
  } catch (_) {}
  if (p == null) {
    messenger.showSnackBar(insyncSnackBar(
        content: const Text('That playlist isn’t there any more')));
    return;
  }
  final playlist = p;
  navigator.push(MaterialPageRoute(
    builder: (ctx) => YtPlaylistScreen(
      playlist: playlist,
      onAdd: (s) => playSongSmart(ctx, s),
      onAddAll: (songs) => playPlaylistSmart(ctx, songs),
      onAddSongs: () => Navigator.of(ctx).push(MaterialPageRoute(
        builder: (route) => YoutubeBrowseScreen(
          visibility: 'public',
          onSelectOverride: (item) async {
            Navigator.of(route).pop();
            try {
              await ApiClient.post('/playlists/${playlist.id}/songs', body: {
                'videoUrl':
                    'https://www.youtube.com/watch?v=${item['videoId']}',
                'title': item['title'],
                'thumbnail': item['thumbnail'],
                'sourceType': 'youtube',
              });
              messenger.showSnackBar(
                  insyncSnackBar(content: Text('Added to “${playlist.name}”')));
            } on ApiException catch (e) {
              messenger.showSnackBar(insyncSnackBar(content: Text(e.message)));
            } catch (_) {}
          },
        ),
      )),
      onRemoveSong: (s) async {
        if (s.id != null) {
          await ApiClient.delete('/playlists/${playlist.id}/songs/${s.id}')
              .catchError((_) => null);
        }
      },
      onReorder: (songs) async {
        await ApiClient.put('/playlists/${playlist.id}/order', body: {
          'songIds': [
            for (final s in songs)
              if (s.id != null) s.id
          ]
        }).catchError((_) => null);
      },
      people: PlaylistPeople(playlist: playlist, onChanged: () {}),
    ),
  ));
}
