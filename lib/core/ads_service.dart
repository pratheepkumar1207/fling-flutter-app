import 'api_client.dart';

/// One ad from InSync Ads Manager, as GET /ads returns it.
class InAd {
  final String id;
  final String campaignId;
  final String goal; // reach | traffic | messages
  final String businessId;
  final String businessName;
  final String? businessLogo;
  final bool verified;
  final String? mediaUrl;
  final String mediaType; // image | video
  final String primaryText;
  final String? headline;
  final String ctaLabel;
  final String? linkUrl;
  final String? chatUserId;

  const InAd({
    required this.id,
    required this.campaignId,
    required this.goal,
    required this.businessId,
    required this.businessName,
    this.businessLogo,
    this.verified = false,
    this.mediaUrl,
    this.mediaType = 'image',
    required this.primaryText,
    this.headline,
    required this.ctaLabel,
    this.linkUrl,
    this.chatUserId,
  });

  factory InAd.fromJson(Map<String, dynamic> j) {
    final b = (j['business'] as Map?) ?? const {};
    return InAd(
      id: j['id'] as String,
      campaignId: j['campaignId'] as String? ?? '',
      goal: j['goal'] as String? ?? 'reach',
      businessId: b['id'] as String? ?? '',
      businessName: b['name'] as String? ?? 'Sponsored',
      businessLogo: b['logoUrl'] as String?,
      verified: b['verified'] == true,
      mediaUrl: j['mediaUrl'] as String?,
      mediaType: j['mediaType'] as String? ?? 'image',
      primaryText: j['primaryText'] as String? ?? '',
      headline: j['headline'] as String?,
      ctaLabel: j['ctaLabel'] as String? ?? 'Learn more',
      linkUrl: j['linkUrl'] as String?,
      chatUserId: j['chatUserId'] as String?,
    );
  }

  /// Something to do when tapped: a link to open or a chat to start.
  bool get hasAction =>
      (linkUrl != null && linkUrl!.isNotEmpty) ||
      (chatUserId != null && chatUserId!.isNotEmpty);
}

class AdBatch {
  final List<InAd> ads;
  final int postsEvery;
  final int storiesEvery;
  const AdBatch(this.ads, {this.postsEvery = 6, this.storiesEvery = 4});
  static const empty = AdBatch(<InAd>[]);
}

/// Talks to the backend's /ads routes. Ads never break a screen: every call
/// swallows errors and falls back to "no ads".
class AdsService {
  AdsService._();

  /// Campaigns hidden or reported in this session, so other screens skip
  /// them before the server's next answer.
  static final Set<String> hiddenCampaigns = {};

  /// Views already counted in this session, by placement and ad, so
  /// scrolling back up doesn't count the same ad again.
  static final Set<String> _viewed = {};

  static Future<AdBatch> fetch(String placement, {int count = 1}) async {
    try {
      final data =
          await ApiClient.get('/ads?placement=$placement&count=$count');
      if (data is! Map) return AdBatch.empty;
      final ads = [
        for (final a in (data['ads'] as List? ?? const []))
          if (a is Map) InAd.fromJson(Map<String, dynamic>.from(a)),
      ].where((a) => !hiddenCampaigns.contains(a.campaignId)).toList();
      return AdBatch(ads,
          postsEvery: (data['postsEvery'] as num?)?.toInt() ?? 6,
          storiesEvery: (data['storiesEvery'] as num?)?.toInt() ?? 4);
    } catch (_) {
      return AdBatch.empty;
    }
  }

  static void _event(InAd ad, String placement, String type, {String? reason}) {
    ApiClient.post('/ads/events', body: {
      'adId': ad.id,
      'placement': placement,
      'type': type,
      if (reason != null) 'reason': reason,
    }).catchError((_) => null);
  }

  /// Counts a view once per ad and placement in this session.
  static void viewed(InAd ad, String placement) {
    if (_viewed.add('$placement:${ad.id}')) _event(ad, placement, 'view');
  }

  static void clicked(InAd ad, String placement) =>
      _event(ad, placement, 'click');

  static void hide(InAd ad, String placement, {String? reason}) {
    hiddenCampaigns.add(ad.campaignId);
    _event(ad, placement, 'hide', reason: reason);
  }

  static void report(InAd ad, String placement, String reason) {
    hiddenCampaigns.add(ad.campaignId);
    _event(ad, placement, 'report', reason: reason);
  }

  static Future<Map<String, dynamic>?> why(InAd ad) async {
    try {
      final r = await ApiClient.get('/ads/${ad.id}/why');
      return r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (_) {
      return null;
    }
  }

  /// Accept or decline a business answering its ad chats from your profile.
  static Future<Map<String, dynamic>> answerLink(
      String accountId, bool accept) async {
    final r = await ApiClient.post(
        '/ads/link/$accountId/${accept ? 'accept' : 'decline'}');
    return r is Map ? Map<String, dynamic>.from(r) : const {};
  }
}
