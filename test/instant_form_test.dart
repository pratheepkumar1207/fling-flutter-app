import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:insync/core/ads_service.dart';
import 'package:insync/widgets/instant_form_sheet.dart';
import 'package:insync/widgets/sponsored_ads.dart';

InAd _ad(Map<String, dynamic> extra) => InAd.fromJson({
      'id': 'ad1',
      'campaignId': 'c1',
      'adSetId': 's1',
      'goal': 'leads',
      'business': {'id': 'b1', 'name': 'Velvet Salon'},
      'primaryText': 'Bridal makeup',
      'ctaLabel': 'Sign up',
      ...extra,
    });

AdLeadForm _form({String type = 'more_volume', String thanks = 'call'}) =>
    AdLeadForm.fromJson({
      'form': {
        'id': 'f1',
        'formType': type,
        'headline': 'Book a trial',
        'consentText': 'I agree to share my details.',
        'thanksHeadline': 'Booked!',
        'thanksAction': thanks,
        'thanksActionValue': '+91 98765 43210',
        'fields': [
          {
            'key': 'full_name',
            'label': 'Full name',
            'type': 'text',
            'prefill': true,
            'value': 'Priya'
          },
          {'key': 'email', 'label': 'Email', 'type': 'email', 'value': ''},
          {
            'key': 'when',
            'label': 'When?',
            'type': 'choice',
            'options': ['This week', 'Next month'],
          },
        ],
      },
      'business': {'name': 'Velvet Salon'},
    });

Future<void> _pump(WidgetTester tester, InstantFormSheet sheet) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: sheet)));
  await tester.pumpAndSettle();
}

void main() {
  group('InAd', () {
    test('reads phase 2 fields', () {
      final a = _ad({'location': 'form', 'formId': 'f1'});
      expect(a.adSetId, 's1');
      expect(a.location, 'form');
      expect(a.formId, 'f1');
      expect(a.hasAction, isTrue);

      final w = _ad({'location': 'whatsapp', 'whatsapp': true});
      expect(w.whatsapp, isTrue);
      expect(w.hasAction, isTrue);

      final c = _ad({'location': 'call', 'phone': '+91 98765 43210'});
      expect(c.phone, '+91 98765 43210');
      expect(c.hasAction, isTrue);

      expect(_ad({'location': 'none'}).hasAction, isFalse);
    });

    test('old ads without a location still work', () {
      expect(_ad({'linkUrl': 'https://x.com'}).location, 'website');
      expect(_ad({'chatUserId': 'u1'}).location, 'chat');
      expect(_ad({}).location, 'none');
    });
  });

  group('tap links', () {
    test('uses the server link with the click id', () {
      final a = _ad({'location': 'website', 'linkUrl': 'https://salon.in'});
      expect(
          adTapUrl(
              a,
              const AdClick(
                  url: 'https://salon.in/?isclid=abc', isclid: 'abc')),
          'https://salon.in/?isclid=abc');
      // No answer from the server: the ad's own link.
      expect(adTapUrl(a, const AdClick()), 'https://salon.in');
    });

    test('WhatsApp and call links', () {
      final w = _ad({'location': 'whatsapp', 'whatsapp': true});
      expect(
          adTapUrl(w, const AdClick(url: 'https://wa.me/919876543210?text=hi')),
          'https://wa.me/919876543210?text=hi');
      expect(adTapUrl(w, const AdClick()), isNull);

      final c = _ad({'location': 'call', 'phone': '+91 98765 43210'});
      expect(adTapUrl(c, const AdClick()), 'tel:+919876543210');
    });

    test('never opens unsafe links', () {
      final a = _ad({'location': 'website', 'linkUrl': 'http://salon.in'});
      expect(adTapUrl(a, const AdClick(url: 'javascript:alert(1)')), isNull);
    });
  });

  test('video milestones', () {
    const s = Duration(seconds: 1);
    expect(videoMilestones(Duration.zero, s * 20), isEmpty);
    expect(videoMilestones(s, s * 20), ['video_play']);
    expect(videoMilestones(s * 11, s * 20),
        ['video_play', 'video_25', 'video_50']);
    expect(videoMilestones(s * 15, s * 40),
        ['video_play', 'video_25', 'thruplay']);
    expect(videoMilestones(const Duration(milliseconds: 9800), s * 10), [
      'video_play',
      'video_25',
      'video_50',
      'video_75',
      'video_100',
      'thruplay'
    ]);
  });

  test('form field checks match the server', () {
    const email = AdFormField(key: 'email', label: 'Email', type: 'email');
    expect(email.check(''), 'Fill in Email');
    expect(email.check('nope'), 'Check the email');
    expect(email.check('a@b.co'), isNull);
    const phone =
        AdFormField(key: 'p', label: 'Phone', type: 'phone', required: false);
    expect(phone.check(''), isNull);
    expect(phone.check('123'), 'Check the phone number');
    const pick = AdFormField(
        key: 'w', label: 'When', type: 'choice', options: ['A', 'B']);
    expect(pick.check('C'), 'Pick an answer');
    expect(pick.check('A'), isNull);
  });

  test('thank-you button links', () {
    expect(thanksLink(_form(thanks: 'call')), 'tel:+919876543210');
    expect(thanksLink(_form(thanks: 'whatsapp')), 'https://wa.me/919876543210');
    expect(thanksLink(_form(thanks: 'none')), isNull);
  });

  testWidgets('fills in, needs consent, then thanks', (tester) async {
    Map<String, String>? sent;
    await _pump(
        tester,
        InstantFormSheet(
          ad: _ad({'location': 'form', 'formId': 'f1'}),
          placement: 'posts',
          loader: () async => _form(),
          submitter: (a) async {
            sent = a;
            return false;
          },
        ));

    expect(find.text('Book a trial'), findsOneWidget);
    expect(find.text('Priya'), findsOneWidget); // filled in

    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(find.text('Fill in Email'), findsOneWidget);
    expect(sent, isNull);

    await tester.enterText(find.byKey(const ValueKey('field-email')), 'p@x.in');
    await tester.tap(find.text('This week'));
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(find.text('Please agree before sending'), findsOneWidget);
    expect(sent, isNull);

    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(
        sent, {'full_name': 'Priya', 'email': 'p@x.in', 'when': 'This week'});
    expect(find.text('Booked!'), findsOneWidget);
    expect(find.text('Call now'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });

  testWidgets('higher-intent forms show a review step', (tester) async {
    var calls = 0;
    await _pump(
        tester,
        InstantFormSheet(
          ad: _ad({'location': 'form', 'formId': 'f1'}),
          placement: 'stories',
          loader: () async => _form(type: 'higher_intent'),
          submitter: (a) async {
            calls++;
            return true;
          },
        ));
    await tester.enterText(find.byKey(const ValueKey('field-email')), 'p@x.in');
    await tester.tap(find.text('Next month'));
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Check your details'), findsOneWidget);
    expect(find.text('p@x.in'), findsOneWidget);
    expect(calls, 0);

    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('You’ve already sent this'), findsOneWidget);
  });
}
