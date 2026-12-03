import 'song.dart';

class Playlist {
  final String id;
  final String name;
  final String visibility; // everyone | friends | followers | following
  final List<Song> songs;
  // Only populated by GET /playlists/user/:id (someone else's playlist) —
  // own playlists via GET /playlists don't carry these.
  final int likeCount;
  final bool isLiked;

  /// 'owner', or 'collaborator' when a friend added you to theirs.
  final String role;

  /// A friend's playlist you were added to: theirs {id, name, avatarUrl}.
  final Map<String, dynamic>? owner;

  /// Friends who can add to it: [{id, name, avatarUrl}].
  final List<Map<String, dynamic>> collaborators;

  bool get isOwner => role == 'owner';
  bool get isShared => !isOwner || collaborators.isNotEmpty;

  /// Under its name: whose it is, who's in it, or who can see it.
  String get subtitle {
    if (!isOwner) {
      return 'with ${'${owner?['name'] ?? 'a friend'}'.split(' ').first}';
    }
    if (collaborators.isNotEmpty) {
      final n = collaborators.length + 1;
      return 'Shared · $n people';
    }
    return kVisibilityLabels[visibility] ?? '';
  }

  Playlist({
    required this.id,
    required this.name,
    this.visibility = 'everyone',
    this.songs = const [],
    this.likeCount = 0,
    this.isLiked = false,
    this.role = 'owner',
    this.owner,
    this.collaborators = const [],
  });

  factory Playlist.fromJson(Map<String, dynamic> json) {
    return Playlist(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      visibility: json['visibility'] as String? ?? 'everyone',
      songs: (json['songs'] as List?)
              ?.map((s) => Song.fromJson(s as Map<String, dynamic>))
              .toList() ??
          const [],
      likeCount: (json['likeCount'] as num?)?.toInt() ?? 0,
      isLiked: json['isLiked'] as bool? ?? false,
      role: json['role'] as String? ?? 'owner',
      owner: json['owner'] is Map
          ? Map<String, dynamic>.from(json['owner'] as Map)
          : null,
      collaborators: ((json['collaborators'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );
  }
}

const kVisibilityLabels = {
  'everyone': '🌎 Everyone',
  'friends': '🤝 Friends',
  'followers': '👥 My followers',
  'following': '➡️ My following',
};
