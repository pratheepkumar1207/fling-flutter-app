class PostAuthor {
  final String id;
  final String name;
  final String? avatarUrl;
  final bool isVerified;

  PostAuthor(
      {required this.id,
      required this.name,
      this.avatarUrl,
      this.isVerified = false});

  factory PostAuthor.fromJson(Map<String, dynamic> json) {
    return PostAuthor(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Unknown',
      avatarUrl: json['avatarUrl'] as String?,
      isVerified: json['isVerified'] == true,
    );
  }
}

/// Mirrors serializePost() in the backend's src/routes/feed.js.
class Post {
  final String id;
  final PostAuthor author;
  final String mediaType;
  final String? text;
  final String? textBackground;
  final String? imageData;
  final String? voiceData;
  final String? videoUrl;
  final String? videoData;
  final String? coverData;
  final List<String> extraImages;
  final List<dynamic>? pollOptions;
  final int? myVote;
  final int likesCount;
  final int commentsCount;
  final bool likedByMe;
  final bool savedByMe;

  /// Reels: you already follow the author (no Follow button).
  final bool followingAuthor;

  /// Reels: times saved, reposted and sent from the share sheet.
  final int savesCount;
  final int repostsCount;
  final int sharesCount;
  final bool isOwn;
  // The author hid their like counts — only they see the number.
  final bool likesHidden;
  final String? location;
  // [{id, name, username, avatarUrl}]
  final List<Map<String, dynamic>> taggedUsers;
  final Map<String, dynamic>? collaborator;
  // The post this one re-shares: {id, mediaType, text, imageData, author}.
  final Map<String, dynamic>? repostOf;
  final bool commentsDisabled;
  final bool hideLikes;
  final bool archived;
  // Subscriber-only: the lowest level that can see it; [locked] when you
  // can't (no media or text is sent then).
  final String? subTier;
  final bool locked;
  // Others may share it only if the author allows sharing.
  final bool canShare;
  final DateTime createdAt;

  /// Every photo, in order.
  List<String> get images =>
      [if (imageData != null) imageData!, ...extraImages];

  Post({
    required this.id,
    required this.author,
    required this.mediaType,
    this.text,
    this.textBackground,
    this.imageData,
    this.voiceData,
    this.videoUrl,
    this.videoData,
    this.coverData,
    this.extraImages = const [],
    this.pollOptions,
    this.myVote,
    this.likesCount = 0,
    this.followingAuthor = true,
    this.savesCount = 0,
    this.repostsCount = 0,
    this.sharesCount = 0,
    this.commentsCount = 0,
    this.likedByMe = false,
    this.savedByMe = false,
    this.isOwn = false,
    this.likesHidden = false,
    this.location,
    this.taggedUsers = const [],
    this.collaborator,
    this.repostOf,
    this.commentsDisabled = false,
    this.hideLikes = false,
    this.archived = false,
    this.subTier,
    this.locked = false,
    this.canShare = true,
    required this.createdAt,
  });

  /// Same post with some fields changed — keeps everything else as is.
  Post copyWith({
    int? likesCount,
    bool? likedByMe,
    bool? savedByMe,
    int? myVote,
    bool? commentsDisabled,
    bool? hideLikes,
    bool? archived,
  }) =>
      Post(
        id: id,
        author: author,
        mediaType: mediaType,
        text: text,
        textBackground: textBackground,
        imageData: imageData,
        voiceData: voiceData,
        videoUrl: videoUrl,
        videoData: videoData,
        coverData: coverData,
        extraImages: extraImages,
        pollOptions: pollOptions,
        myVote: myVote ?? this.myVote,
        likesCount: likesCount ?? this.likesCount,
        commentsCount: commentsCount,
        likedByMe: likedByMe ?? this.likedByMe,
        savedByMe: savedByMe ?? this.savedByMe,
        followingAuthor: followingAuthor,
        savesCount: savesCount,
        repostsCount: repostsCount,
        sharesCount: sharesCount,
        isOwn: isOwn,
        likesHidden: likesHidden,
        location: location,
        taggedUsers: taggedUsers,
        collaborator: collaborator,
        repostOf: repostOf,
        commentsDisabled: commentsDisabled ?? this.commentsDisabled,
        hideLikes: hideLikes ?? this.hideLikes,
        archived: archived ?? this.archived,
        subTier: subTier,
        locked: locked,
        canShare: canShare,
        createdAt: createdAt,
      );

  factory Post.fromJson(Map<String, dynamic> json) {
    return Post(
      id: json['id'] as String,
      author: PostAuthor.fromJson(json['author'] as Map<String, dynamic>),
      mediaType: json['mediaType'] as String? ?? 'text',
      text: json['text'] as String?,
      textBackground: json['textBackground'] as String?,
      imageData: json['imageData'] as String?,
      voiceData: json['voiceData'] as String?,
      videoUrl: json['videoUrl'] as String?,
      videoData: json['videoData'] as String?,
      coverData: json['coverData'] as String?,
      extraImages:
          (json['extraImages'] as List? ?? []).whereType<String>().toList(),
      pollOptions: json['pollOptions'] as List?,
      myVote: json['myVote'] as int?,
      likesCount: json['likesCount'] as int? ?? 0,
      followingAuthor: json['followingAuthor'] as bool? ?? true,
      savesCount: (json['savesCount'] as num?)?.toInt() ?? 0,
      repostsCount: (json['repostsCount'] as num?)?.toInt() ?? 0,
      sharesCount: (json['sharesCount'] as num?)?.toInt() ?? 0,
      commentsCount: json['commentsCount'] as int? ?? 0,
      likedByMe: json['likedByMe'] as bool? ?? false,
      savedByMe: json['savedByMe'] as bool? ?? false,
      isOwn: json['isOwn'] as bool? ?? false,
      likesHidden: json['likesHidden'] as bool? ?? false,
      location: json['location'] as String?,
      taggedUsers: ((json['taggedUsers'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      collaborator: json['collaborator'] is Map
          ? Map<String, dynamic>.from(json['collaborator'] as Map)
          : null,
      repostOf: json['repostOf'] is Map
          ? Map<String, dynamic>.from(json['repostOf'] as Map)
          : null,
      commentsDisabled: json['commentsDisabled'] as bool? ?? false,
      canShare: json['canShare'] != false,
      hideLikes: json['hideLikes'] as bool? ?? false,
      archived: json['archived'] as bool? ?? false,
      subTier: json['subTier'] as String?,
      locked: json['locked'] == true,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
