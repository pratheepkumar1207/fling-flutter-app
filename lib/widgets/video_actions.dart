import 'package:flutter/material.dart';

import '../core/active_room_holder.dart';
import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../core/smart_play_song.dart';
import '../models/song.dart';
import '../screens/lobby/watch_room_creator.dart';
import '../theme/app_colors.dart';
import '../theme/insync_icons.dart';
import 'avatar.dart';
import 'insync_snack.dart';
import 'plan_lobby_sheet.dart';
import 'share_bottom_sheet.dart';
import 'yt_lists.dart';

/// Hold any video (Dec 2026): Like, Save to playlist, Share, Play now,
/// Watch later. Works for songs and videos anywhere in the app.
Future<void> showVideoActions(BuildContext context, Song song,
    {VoidCallback? onChanged, VoidCallback? onPlayNow}) async {
  final url = _urlOf(song);
  if (url == null) return;
  bool? liked;
  try {
    final list = await ApiClient.get('/liked-songs') as List;
    liked = list.any((e) => (e as Map)['videoUrl'] == url);
  } catch (_) {}
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  void snack(String t) =>
      messenger.showSnackBar(insyncSnackBar(content: Text(t)));
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        side: BorderSide(color: Colors.white, width: 0.5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) {
      Widget tile(InIconData icon, String label, Future<void> Function() go) =>
          ListTile(
            leading: InIcon(icon, color: Colors.white, size: 21),
            title: Text(label,
                style: const TextStyle(color: Colors.white, fontSize: 14.5)),
            onTap: () async {
              Navigator.of(sheet).pop();
              await go();
            },
          );
      return SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Row(children: [
              YtThumb(src: song.thumbnail, width: 84),
              const SizedBox(width: 10),
              Expanded(
                child: Text(song.title ?? 'Untitled',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14)),
              ),
            ]),
          ),
          const Divider(height: 1, color: Colors.white24),
          tile(InIcons.heart,
              liked == true ? 'Remove from Liked' : 'Add to Liked', () async {
            try {
              if (liked == true) {
                await ApiClient.delete('/liked-songs', body: {'videoUrl': url});
                snack('Removed from Liked');
              } else {
                await ApiClient.post('/liked-songs', body: _body(song, url));
                snack('Added to Liked');
              }
              onChanged?.call();
            } catch (_) {
              snack('Couldn’t update Liked');
            }
          }),
          tile(InIcons.plus, 'Save to playlist', () async {
            if (context.mounted) {
              await showSaveToPlaylist(context, song, onChanged: onChanged);
            }
          }),
          tile(InIcons.share, 'Share', () async {
            if (context.mounted) await showShareVideo(context, song);
          }),
          tile(InIcons.play, 'Play now', () async {
            if (onPlayNow != null) {
              onPlayNow();
            } else if (context.mounted) {
              await playSongSmart(context, song);
            }
          }),
          tile(InIcons.hourglass, 'Watch later', () async {
            try {
              await ApiClient.post('/watch-later', body: _body(song, url));
              snack('Saved to Watch later');
              onChanged?.call();
            } catch (_) {
              snack('Couldn’t save it');
            }
          }),
          const SizedBox(height: 6),
        ]),
      );
    },
  );
}

String? _urlOf(Song s) => s.videoId != null
    ? 'https://www.youtube.com/watch?v=${s.videoId}'
    : s.videoUrl;

Map<String, dynamic> _body(Song s, String url) => {
      'videoUrl': url,
      'title': s.title,
      'thumbnail': s.thumbnail,
      'sourceType': s.sourceType,
    };

/// Tick the playlists this video should be in; untick to take it out.
Future<void> showSaveToPlaylist(BuildContext context, Song song,
    {VoidCallback? onChanged}) async {
  final url = _urlOf(song);
  if (url == null) return;
  List<Map<String, dynamic>> lists;
  try {
    lists = ((await ApiClient.get('/playlists')) as List)
        .cast<Map<String, dynamic>>();
  } catch (_) {
    lists = [];
  }
  if (!context.mounted) return;
  // playlist id -> the song's id in it, when it's there
  final inIt = <String, String?>{
    for (final p in lists)
      for (final s in (p['songs'] as List? ?? const []))
        if ((s as Map)['videoUrl'] == url) p['id'] as String: s['id'] as String?
  };
  final messenger = ScaffoldMessenger.of(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        side: BorderSide(color: Colors.white, width: 0.5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => StatefulBuilder(builder: (sheet, set) {
      Future<void> toggle(Map<String, dynamic> p) async {
        final id = p['id'] as String;
        try {
          if (inIt.containsKey(id)) {
            final songId = inIt[id];
            set(() => inIt.remove(id));
            if (songId != null) {
              await ApiClient.delete('/playlists/$id/songs/$songId');
            }
          } else {
            set(() => inIt[id] = null);
            final added = await ApiClient.post('/playlists/$id/songs',
                body: _body(song, url));
            inIt[id] = (added as Map?)?['id'] as String?;
          }
          onChanged?.call();
        } on ApiException catch (e) {
          messenger.showSnackBar(insyncSnackBar(content: Text(e.message)));
        } catch (_) {}
      }

      return SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.75),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Save to playlist',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800)),
              ),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final p in lists)
                  CheckboxListTile(
                    value: inIt.containsKey(p['id']),
                    onChanged: (_) => toggle(p),
                    activeColor: AppColors.primary,
                    checkColor: Colors.white,
                    side: const BorderSide(color: Colors.white, width: 1.5),
                    title: Text('${p['name']}',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: Text(
                        '${(p['songs'] as List? ?? const []).length} songs',
                        style:
                            const TextStyle(color: Colors.white, fontSize: 12)),
                  ),
              ]),
            ),
            const Divider(height: 1, color: Colors.white24),
            ListTile(
              leading: const InIcon(InIcons.plus, color: Colors.white),
              title: const Text('New playlist',
                  style: TextStyle(color: Colors.white)),
              onTap: () async {
                final name = await _askName(sheet);
                if (name == null) return;
                try {
                  final p = await ApiClient.post('/playlists',
                      body: {'name': name, 'visibility': 'everyone'});
                  final id = (p as Map)['id'] as String;
                  await ApiClient.post('/playlists/$id/songs',
                      body: _body(song, url));
                  if (sheet.mounted) Navigator.of(sheet).pop();
                  messenger.showSnackBar(
                      insyncSnackBar(content: Text('Saved to $name')));
                  onChanged?.call();
                } on ApiException catch (e) {
                  messenger
                      .showSnackBar(insyncSnackBar(content: Text(e.message)));
                } catch (_) {}
              },
            ),
          ]),
        ),
      );
    }),
  );
}

Future<String?> _askName(BuildContext context) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: Colors.black,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Colors.white)),
      title: const Text('New playlist', style: TextStyle(color: Colors.white)),
      content: TextField(
        controller: c,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (v) =>
            Navigator.of(d).pop(v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(d).pop(),
            child: const Text('Cancel', style: TextStyle(color: Colors.white))),
        TextButton(
            onPressed: () => Navigator.of(d)
                .pop(c.text.trim().isEmpty ? null : c.text.trim()),
            child: const Text('Create',
                style: TextStyle(
                    color: AppColors.primary, fontWeight: FontWeight.w700))),
      ],
    ),
  );
}

/// Share a video: pick people, then send it to them in chat, or watch it
/// together in a new lobby with them (or add it to your lobby if you're in
/// one).
Future<void> showShareVideo(BuildContext context, Song song) async {
  final url = _urlOf(song);
  if (url == null) return;
  List<Map<String, dynamic>> friends = const [];
  try {
    friends = ((await ApiClient.get('/friends')) as List)
        .cast<Map<String, dynamic>>();
  } catch (_) {}
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final picked = <String>{};
  final inLobby = ActiveRoomHolder.controller != null;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
        side: BorderSide(color: Colors.white, width: 0.5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => StatefulBuilder(builder: (sheet, set) {
      final names = [
        for (final f in friends)
          if (picked.contains(f['id'])) '${f['name'] ?? ''}'.split(' ').first
      ];
      final who = names.isEmpty
          ? 'Pick people above'
          : names.length <= 2
              ? names.join(' and ')
              : '${names.take(2).join(', ')} and ${names.length - 2} more';

      Widget option(InIconData icon, String title, String sub, bool red,
              VoidCallback? onTap) =>
          Opacity(
            opacity: onTap == null ? 0.5 : 1,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: red ? AppColors.primary : Colors.white)),
                child: Row(children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: red ? AppColors.primary : Colors.black,
                        border: red ? null : Border.all(color: Colors.white)),
                    alignment: Alignment.center,
                    child: InIcon(icon, size: 19, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700)),
                          Text(sub,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        ]),
                  ),
                ]),
              ),
            ),
          );

      Future<void> send() async {
        Navigator.of(sheet).pop();
        var ok = 0;
        for (final id in picked) {
          try {
            await ApiClient.post('/messages/$id', body: {
              'text': '${song.title ?? 'Watch this'}\n$url',
            });
            ok++;
          } catch (_) {}
        }
        messenger.showSnackBar(insyncSnackBar(
            content: Text(ok > 0 ? 'Sent' : 'Couldn’t send it')));
      }

      Future<void> together() async {
        Navigator.of(sheet).pop();
        if (inLobby) {
          ActiveRoomHolder.controller?.queueAdd({
            'videoUrl': url,
            'title': song.title,
            'thumbnail': song.thumbnail,
            'sourceType': song.sourceType,
          });
          messenger.showSnackBar(
              insyncSnackBar(content: const Text('Added to your lobby')));
          return;
        }
        if (!context.mounted) return;
        await createWatchRoomAndEnter(
          context,
          sourceType: song.sourceType,
          videoUrl: url,
          visibility: 'private',
          videoTitle: song.title,
          videoThumbnail: song.thumbnail,
          inviteUserIds: picked.toList(),
        );
      }

      return SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Share',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w800)),
            ),
          ),
          SizedBox(
            height: 82,
            child: friends.isEmpty
                ? const Center(
                    child: Text('Add friends to share with them here',
                        style: TextStyle(color: Colors.white)))
                : ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final f in friends)
                        GestureDetector(
                          onTap: () => set(() => picked.contains(f['id'])
                              ? picked.remove(f['id'])
                              : picked.add(f['id'] as String)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Column(children: [
                              Stack(clipBehavior: Clip.none, children: [
                                Avatar(
                                    src: f['avatarUrl'] as String?,
                                    name: f['name'] as String?),
                                if (picked.contains(f['id']))
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: Container(
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                          color: AppColors.primary,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                              color: Colors.black, width: 2)),
                                      child: const InIcon(InIcons.check,
                                          size: 10, color: Colors.white),
                                    ),
                                  ),
                              ]),
                              const SizedBox(height: 4),
                              Text('${f['name'] ?? ''}'.split(' ').first,
                                  style: const TextStyle(
                                      color: Colors.white, fontSize: 11)),
                            ]),
                          ),
                        ),
                    ],
                  ),
          ),
          option(
              InIcons.send,
              'Send video',
              picked.isEmpty ? 'Pick people above' : 'To $who in chat',
              false,
              picked.isEmpty ? null : send),
          option(
              InIcons.users,
              inLobby ? 'Add to my lobby' : 'Watch together',
              inLobby
                  ? 'Plays next in the lobby you’re in'
                  : picked.isEmpty
                      ? 'A new lobby with them, playing this'
                      : 'New lobby with $who, playing this',
              true,
              inLobby || picked.isNotEmpty ? together : null),
          option(
              InIcons.calendar,
              'Plan for later',
              picked.isEmpty
                  ? 'Pick a time — friends get a reminder'
                  : 'Pick a time with $who',
              false, () {
            Navigator.of(sheet).pop();
            showPlanLobby(context, song: song, invitees: {...picked});
          }),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: TextButton.icon(
              onPressed: () {
                Navigator.of(sheet).pop();
                showShareBottomSheet(context, text: song.title, url: url);
              },
              icon: const InIcon(InIcons.link, size: 16, color: Colors.white),
              label: const Text('Link, WhatsApp and more',
                  style: TextStyle(color: Colors.white)),
            ),
          ),
        ]),
      );
    }),
  );
}
