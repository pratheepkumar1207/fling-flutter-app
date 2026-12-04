import 'package:flutter/foundation.dart';

import 'api_client.dart';

/// One ad from InSync Ads Manager, as GET /ads returns it.
class InAd {
  final String id;
  final String campaignId;
  final String adSetId;
  final String goal; // awareness | traffic | engagement | leads | sales
  /// Where a tap takes people: website | form | whatsapp | chat | call |
  /// profile | none.
  final String location;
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
  final String? formId;
  final bool whatsapp;
  final String? phone;

  const InAd({
    required this.id,
    required this.campaignId,
    this.adSetId = '',
    required this.goal,
    this.location = 'none',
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
    this.formId,
    this.whatsapp = false,
    this.phone,
  });

  factory InAd.fromJson(Map<String, dynamic> j) {
    final b = (j['business'] as Map?) ?? const {};
    final link = j['linkUrl'] as String?;
    final chat = j['chatUserId'] as String?;
    return InAd(
      id: j['id'] as String,
      campaignId: j['campaignId'] as String? ?? '',
      adSetId: j['adSetId'] as String? ?? '',
      goal: j['goal'] as String? ?? 'awareness',
      // Ads from before ad sets have no location: work it out.
      location: j['location'] as String? ??
          (link != null && link.isNotEmpty
              ? 'website'
              : chat != null && chat.isNotEmpty
                  ? 'chat'
                  : 'none'),
      businessId: b['id'] as String? ?? '',
      businessName: b['name'] as String? ?? 'Sponsored',
      businessLogo: b['logoUrl'] as String?,
      verified: b['verified'] == true,
      mediaUrl: j['mediaUrl'] as String?,
      mediaType: j['mediaType'] as String? ?? 'image',
      primaryText: j['primaryText'] as String? ?? '',
      headline: j['headline'] as String?,
      ctaLabel: j['ctaLabel'] as String? ?? 'Learn more',
      linkUrl: link,
      chatUserId: chat,
      formId: j['formId'] as String?,
      whatsapp: j['whatsapp'] == true,
      phone: j['phone'] as String?,
    );
  }

  bool _has(String? s) => s != null && s.isNotEmpty;

  /// Something to do when tapped: a link, chat, form, WhatsApp or call.
  bool get hasAction =>
      _has(linkUrl) ||
      _has(chatUserId) ||
      _has(formId) ||
      whatsapp ||
      _has(phone);
}

class AdBatch {
  final List<InAd> ads;
  final int postsEvery;
  final int storiesEvery;
  const AdBatch(this.ads, {this.postsEvery = 6, this.storiesEvery = 4});
  static const empty = AdBatch(<InAd>[]);
}

/// What the server answers to a tap: the link to open (website with a click
/// id, WhatsApp with a ref code, or tel:).
class AdClick {
  final String? url;
  final String? isclid;
  final String? ref;
  const AdClick({this.url, this.isclid, this.ref});
}

/// One question on an instant form.
class AdFormField {
  final String key;
  final String label;
  final String type; // text | email | phone | choice | date
  final bool required;
  final List<String> options;
  final String value; // filled in from the person's profile, if any

  const AdFormField({
    required this.key,
    required this.label,
    this.type = 'text',
    this.required = true,
    this.options = const [],
    this.value = '',
  });

  factory AdFormField.fromJson(Map<String, dynamic> j) => AdFormField(
        key: j['key'] as String? ?? '',
        label: j['label'] as String? ?? '',
        type: j['type'] as String? ?? 'text',
        required: j['required'] != false,
        options: [
          for (final o in (j['options'] as List? ?? const [])) o.toString()
        ],
        value: j['value'] as String? ?? '',
      );

  /// Same checks as the server, so mistakes show before sending.
  String? check(String v) {
    v = v.trim();
    if (v.isEmpty) return required ? 'Fill in $label' : null;
    if (type == 'email' && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v)) {
      return 'Check the email';
    }
    if (type == 'phone' && v.replaceAll(RegExp(r'\D'), '').length < 8) {
      return 'Check the phone number';
    }
    if (type == 'choice' && !options.contains(v)) return 'Pick an answer';
    return null;
  }
}

/// An instant form, as GET /ads/forms/:id returns it.
class AdLeadForm {
  final String id;
  final String formType; // more_volume | higher_intent
  final String headline;
  final String? description;
  final String? privacyUrl;
  final String consentText;
  final String thanksHeadline;
  final String? thanksText;
  final String thanksAction; // none | website | call | whatsapp
  final String? thanksActionValue;
  final List<AdFormField> fields;
  final String businessName;
  final String? businessLogo;

  const AdLeadForm({
    required this.id,
    this.formType = 'more_volume',
    required this.headline,
    this.description,
    this.privacyUrl,
    required this.consentText,
    required this.thanksHeadline,
    this.thanksText,
    this.thanksAction = 'none',
    this.thanksActionValue,
    required this.fields,
    required this.businessName,
    this.businessLogo,
  });

  bool get higherIntent => formType == 'higher_intent';

  factory AdLeadForm.fromJson(Map<String, dynamic> j, {String? fallbackName}) {
    final f = Map<String, dynamic>.from(j['form'] as Map? ?? const {});
    final b = (j['business'] as Map?) ?? const {};
    return AdLeadForm(
      id: f['id'] as String? ?? '',
      formType: f['formType'] as String? ?? 'more_volume',
      headline: f['headline'] as String? ?? 'Get in touch',
      description: f['description'] as String?,
      privacyUrl: f['privacyUrl'] as String?,
      consentText: f['consentText'] as String? ??
          'By submitting, you agree to share this information with the business.',
      thanksHeadline:
          f['thanksHeadline'] as String? ?? 'Thanks, you’re all set',
      thanksText: f['thanksText'] as String?,
      thanksAction: f['thanksAction'] as String? ?? 'none',
      thanksActionValue: f['thanksActionValue'] as String?,
      fields: [
        for (final x in (f['fields'] as List? ?? const []))
          if (x is Map) AdFormField.fromJson(Map<String, dynamic>.from(x)),
      ],
      businessName: b['name'] as String? ?? fallbackName ?? 'Business',
      businessLogo: b['logoUrl'] as String?,
    );
  }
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

  /// Video milestones already sent, so a looping video counts once.
  static final Set<String> _videoSent = {};

  static String get device {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'unknown';
    }
  }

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

  static Future<dynamic> _event(InAd ad, String placement, String type,
      {String? reason}) {
    return ApiClient.post('/ads/events', body: {
      'adId': ad.id,
      'placement': placement,
      'type': type,
      'device': device,
      if (reason != null) 'reason': reason,
    }).catchError((_) => null);
  }

  /// Counts a view once per ad and placement in this session.
  static void viewed(InAd ad, String placement) {
    if (_viewed.add('$placement:${ad.id}')) _event(ad, placement, 'view');
  }

  /// Counts a tap and returns where to send the person.
  static Future<AdClick> clicked(InAd ad, String placement) async {
    final r = await _event(ad, placement, 'click');
    if (r is! Map) return const AdClick();
    return AdClick(
        url: r['url'] as String?,
        isclid: r['isclid'] as String?,
        ref: r['ref'] as String?);
  }

  /// video_play | video_25 | video_50 | video_75 | video_100 | thruplay,
  /// each once per ad and placement in this session.
  static void video(InAd ad, String placement, String type) {
    if (_videoSent.add('$placement:${ad.id}:$type')) {
      _event(ad, placement, type);
    }
  }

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

  /// The ad's instant form with the person's details filled in. Throws
  /// ApiException when it's gone.
  static Future<AdLeadForm> form(InAd ad) async {
    final r = await ApiClient.get(
        '/ads/forms/${Uri.encodeComponent(ad.formId ?? '')}?adId=${Uri.encodeComponent(ad.id)}');
    return AdLeadForm.fromJson(Map<String, dynamic>.from(r as Map),
        fallbackName: ad.businessName);
  }

  /// Sends answers. Returns true when this person had already sent them.
  static Future<bool> submitLead(
      InAd ad, String placement, Map<String, String> answers) async {
    final r = await ApiClient.post('/ads/leads', body: {
      'adId': ad.id,
      'placement': placement,
      'answers': answers,
      'consent': true,
    });
    return r is Map && r['already'] == true;
  }

  /// Accept or decline a business answering its ad chats from your profile.
  static Future<Map<String, dynamic>> answerLink(
      String accountId, bool accept) async {
    final r = await ApiClient.post(
        '/ads/link/$accountId/${accept ? 'accept' : 'decline'}');
    return r is Map ? Map<String, dynamic>.from(r) : const {};
  }
}
