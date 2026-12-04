import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insync/core/ads_service.dart';
import 'package:insync/widgets/sponsored_ads.dart';

InAd _ad(String id, {String goal = 'traffic'}) => InAd.fromJson({
      'id': id,
      'campaignId': 'c-$id',
      'goal': goal,
      'business': {'id': 'b1', 'name': 'Spice Route Kitchen', 'verified': true},
      'mediaUrl': null,
      'mediaType': 'image',
      'primaryText': 'Biryani Fridays',
      'headline': 'Flat 20% off',
      'ctaLabel': 'Order now',
      'linkUrl': goal == 'traffic' ? 'https://example.com' : null,
    });

void main() {
  test('feed ads come after every N posts and rotate', () {
    final f = FeedAds()
      ..ads = [_ad('a'), _ad('b')]
      ..every = 3;
    expect(f.after(1), isNull);
    expect(f.after(3)?.id, 'a');
    expect(f.after(6)?.id, 'b');
    expect(f.after(9)?.id, 'a');
    AdsService.hiddenCampaigns.add('c-b');
    expect(f.after(6), isNull);
    AdsService.hiddenCampaigns.clear();
  });

  test('reach ads have no button', () {
    expect(_ad('r', goal: 'reach').hasAction, isFalse);
    expect(_ad('t').hasAction, isTrue);
  });

  testWidgets('sponsored post shows the label, text and button',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(children: [SponsoredPostCard(ad: _ad('a'))]))));
    expect(find.text('Sponsored'), findsOneWidget);
    expect(find.text('Spice Route Kitchen'), findsOneWidget);
    expect(find.text('Flat 20% off'), findsOneWidget);
    expect(find.text('Order now'), findsOneWidget);

    await tester.tap(find.byTooltip('Ad options'));
    await tester.pumpAndSettle();
    expect(find.text('Hide ad'), findsOneWidget);
    expect(find.text('Why am I seeing this ad?'), findsOneWidget);
    expect(find.text('Go ad-free with VIP'), findsOneWidget);
  });
}
