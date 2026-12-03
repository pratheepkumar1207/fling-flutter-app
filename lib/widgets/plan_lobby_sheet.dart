import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api_client.dart';
import '../core/api_exception.dart';
import '../models/song.dart';
import '../screens/lobby/youtube_browse_screen.dart';
import '../theme/app_colors.dart';
import '../theme/insync_icons.dart';
import 'insync_snack.dart';
import 'playlist_people.dart';
import 'yt_lists.dart';

/// Plan a lobby for later (Dec 2026): "Movie night, Sat 9 PM" with friends.
/// It shows in Events for them; everyone invited gets a reminder push a few
/// minutes before it starts. Returns true once planned.
Future<bool> showPlanLobby(BuildContext context,
    {Song? song, Set<String> invitees = const {}}) async {
  final planned = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.black,
    shape: const RoundedRectangleBorder(
        side: BorderSide(color: Colors.white, width: 0.5),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _PlanLobbySheet(song: song, invitees: invitees),
  );
  return planned == true;
}

class _PlanLobbySheet extends StatefulWidget {
  final Song? song;
  final Set<String> invitees;
  const _PlanLobbySheet({this.song, required this.invitees});

  @override
  State<_PlanLobbySheet> createState() => _PlanLobbySheetState();
}

class _PlanLobbySheetState extends State<_PlanLobbySheet> {
  final _name = TextEditingController(text: 'Movie night');
  late Song? _song = widget.song;
  late final Set<String> _people = {...widget.invitees};
  DateTime? _at;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final quick = _quickTimes();
    _at = quick.isEmpty ? null : quick.first.value;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Tonight 9 PM (if it's still early enough), tomorrow 9 PM, Saturday 9 PM.
  List<MapEntry<String, DateTime>> _quickTimes() {
    final now = DateTime.now();
    DateTime at(DateTime d) => DateTime(d.year, d.month, d.day, 21);
    final out = <MapEntry<String, DateTime>>[];
    final tonight = at(now);
    if (tonight.difference(now).inMinutes >= 30) {
      out.add(MapEntry('Tonight 9 PM', tonight));
    }
    out.add(MapEntry('Tomorrow 9 PM', at(now.add(const Duration(days: 1)))));
    var sat = now.add(Duration(days: (DateTime.saturday - now.weekday) % 7));
    if (!at(sat).isAfter(now.add(const Duration(days: 1)))) {
      sat = sat.add(const Duration(days: 7));
    }
    out.add(MapEntry('Sat 9 PM', at(sat)));
    return out;
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _at ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 59)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime:
          TimeOfDay.fromDateTime(_at ?? now.add(const Duration(hours: 1))),
    );
    if (time == null) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!at.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(insyncSnackBar(
            content: const Text('Pick a time a little later than now')));
      }
      return;
    }
    setState(() => _at = at);
  }

  void _pickVideo() => Navigator.of(context).push(MaterialPageRoute(
        builder: (route) => YoutubeBrowseScreen(
          visibility: 'private',
          onSelectOverride: (item) {
            Navigator.of(route).pop();
            setState(() => _song = Song(
                videoUrl: 'https://www.youtube.com/watch?v=${item['videoId']}',
                title: item['title'] as String?,
                thumbnail: item['thumbnail'] as String?,
                sourceType: 'youtube'));
          },
        ),
      ));

  Future<void> _invite() async {
    final ids = await pickFriends(context,
        title: 'Who’s coming?', action: 'Done', initial: _people);
    if (ids != null) {
      setState(() => _people
        ..clear()
        ..addAll(ids));
    }
  }

  Future<void> _create() async {
    final at = _at;
    if (at == null) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final s = _song;
    final url = s?.videoUrl ??
        (s?.videoId != null
            ? 'https://www.youtube.com/watch?v=${s!.videoId}'
            : null);
    try {
      final room = await ApiClient.post('/rooms', body: {
        'roomType': url != null ? 'watch' : 'voice',
        if (url != null) ...{
          'sourceType': s!.sourceType,
          'videoUrl': url,
          'videoTitle': s.title,
          'videoThumbnail': s.thumbnail,
        },
        'visibility': 'private',
        'title': _name.text.trim().isEmpty ? 'Movie night' : _name.text.trim(),
        'scheduledAt': at.toUtc().toIso8601String(),
      }) as Map<String, dynamic>;
      if (_people.isNotEmpty) {
        await ApiClient.post('/rooms/${room['id']}/invite',
            body: {'userIds': _people.toList()}).catchError((_) => null);
      }
      navigator.pop(true);
      messenger.showSnackBar(insyncSnackBar(
          content: Text(
              'Planned for ${DateFormat('EEE h:mm a').format(at)} · it’s in Events, reminders on')));
    } on ApiException catch (e) {
      messenger.showSnackBar(insyncSnackBar(content: Text(e.message)));
      if (mounted) setState(() => _busy = false);
    } catch (_) {
      messenger.showSnackBar(
          insyncSnackBar(content: const Text('Couldn’t plan it. Try again.')));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quick = _quickTimes();
    final at = _at;
    final custom = at != null && !quick.any((q) => q.value == at);
    Widget chip(String label, bool on, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 8),
          child: ChoiceChip(
            label: Text(label),
            selected: on,
            onSelected: (_) => onTap(),
            showCheckmark: false,
            selectedColor: AppColors.primary,
            backgroundColor: Colors.black,
            side: BorderSide(color: on ? AppColors.primary : Colors.white),
            labelStyle: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w700),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Plan a lobby',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                const Text(
                    'Friends you invite see it in Events and get a reminder before it starts.',
                    style: TextStyle(color: Colors.white, fontSize: 12.5)),
                const SizedBox(height: 14),
                TextField(
                  controller: _name,
                  maxLength: 60,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Name',
                    labelStyle: const TextStyle(color: Colors.white),
                    counterText: '',
                    isDense: true,
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Colors.white)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.primary)),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('WHEN',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(children: [
                  for (final q in quick)
                    chip(q.key, at == q.value,
                        () => setState(() => _at = q.value)),
                  chip(
                      custom
                          ? DateFormat('EEE d MMM, h:mm a').format(at)
                          : 'Pick a time…',
                      custom,
                      _pickTime),
                ]),
                const SizedBox(height: 6),
                const Text('WATCHING',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickVideo,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white)),
                    child: Row(children: [
                      if (_song != null)
                        ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: YtThumb(src: _song!.thumbnail, width: 84))
                      else
                        Container(
                          width: 84,
                          height: 47,
                          decoration: BoxDecoration(
                              color: const Color(0xFF3A0A12),
                              borderRadius: BorderRadius.circular(6)),
                          alignment: Alignment.center,
                          child:
                              const InIcon(InIcons.plus, color: Colors.white),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                            _song?.title ??
                                'Pick a video — or leave it and choose when it starts',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13)),
                      ),
                      if (_song != null)
                        IconButton(
                          tooltip: 'Remove video',
                          onPressed: () => setState(() => _song = null),
                          icon: const InIcon(InIcons.close,
                              size: 16, color: Colors.white),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white),
                      minimumSize: const Size.fromHeight(44)),
                  onPressed: _invite,
                  icon: const InIcon(InIcons.useradd,
                      size: 16, color: Colors.white),
                  label: Text(_people.isEmpty
                      ? 'Invite friends'
                      : '${_people.length} friend${_people.length == 1 ? '' : 's'} invited · change'),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48)),
                  onPressed: _busy || at == null ? null : _create,
                  child: Text(at == null
                      ? 'Pick a time'
                      : 'Plan for ${DateFormat('EEE h:mm a').format(at)}'),
                ),
              ]),
        ),
      ),
    );
  }
}
