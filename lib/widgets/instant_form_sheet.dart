import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/ads_service.dart';
import '../core/api_exception.dart';
import '../theme/app_colors.dart';
import '../theme/insync_icons.dart';
import 'app_image.dart';

/// An ad's instant form as a bottom sheet over the ad: questions with the
/// person's details filled in, a review step for higher-intent forms, and a
/// thank-you screen. Nothing is sent until they agree and tap Submit.
Future<void> showInstantForm(
    BuildContext context, InAd ad, String placement) async {
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.black,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: AppColors.primary, width: 1)),
    builder: (_) => InstantFormSheet(ad: ad, placement: placement),
  );
}

/// Opens a link the form gives (privacy page, thank-you button).
Future<void> _open(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  final external = uri.scheme == 'tel' || uri.host == 'wa.me';
  await launchUrl(uri,
          mode: external
              ? LaunchMode.externalApplication
              : LaunchMode.inAppBrowserView)
      .catchError((_) => false);
}

/// The thank-you button's link, or null when there's no button.
String? thanksLink(AdLeadForm f) {
  final v = f.thanksActionValue?.trim() ?? '';
  if (v.isEmpty) return null;
  final digits = v.replaceAll(RegExp(r'[^\d+]'), '');
  switch (f.thanksAction) {
    case 'website':
      return v.startsWith('https://') ? v : null;
    case 'call':
      return digits.isEmpty ? null : 'tel:$digits';
    case 'whatsapp':
      final d = digits.replaceAll('+', '');
      return d.isEmpty ? null : 'https://wa.me/$d';
  }
  return null;
}

String thanksLabel(String action) => switch (action) {
      'website' => 'Visit website',
      'call' => 'Call now',
      'whatsapp' => 'WhatsApp us',
      _ => '',
    };

enum _Step { loading, error, questions, review, thanks }

class InstantFormSheet extends StatefulWidget {
  final InAd ad;
  final String placement;

  /// Lets tests skip the network.
  final Future<AdLeadForm> Function()? loader;
  final Future<bool> Function(Map<String, String> answers)? submitter;

  const InstantFormSheet(
      {super.key,
      required this.ad,
      required this.placement,
      this.loader,
      this.submitter});

  @override
  State<InstantFormSheet> createState() => _InstantFormSheetState();
}

class _InstantFormSheetState extends State<InstantFormSheet> {
  _Step _step = _Step.loading;
  String _error = '';
  AdLeadForm? _form;
  final Map<String, TextEditingController> _text = {};
  final Map<String, String> _picked = {};
  final Map<String, String?> _fieldErrors = {};
  bool _consent = false;
  bool _sending = false;
  bool _already = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _step = _Step.loading);
    try {
      final f = await (widget.loader ?? () => AdsService.form(widget.ad))();
      if (!mounted) return;
      for (final x in f.fields) {
        if (x.type == 'choice') {
          if (x.options.contains(x.value)) _picked[x.key] = x.value;
        } else {
          _text[x.key] = TextEditingController(text: x.value);
        }
      }
      setState(() {
        _form = f;
        _step = _Step.questions;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ApiException ? e.message : 'Couldn’t open the form.';
        _step = _Step.error;
      });
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _valueOf(AdFormField f) =>
      f.type == 'choice' ? (_picked[f.key] ?? '') : (_text[f.key]?.text ?? '');

  Map<String, String> get _answers => {
        for (final f in _form!.fields)
          if (_valueOf(f).trim().isNotEmpty) f.key: _valueOf(f).trim(),
      };

  bool _checkAll() {
    var ok = true;
    for (final f in _form!.fields) {
      final e = f.check(_valueOf(f));
      _fieldErrors[f.key] = e;
      if (e != null) ok = false;
    }
    setState(() {});
    return ok;
  }

  void _next() {
    if (!_checkAll()) return;
    if (!_consent) {
      setState(() => _error = 'Please agree before sending');
      return;
    }
    _error = '';
    if (_form!.higherIntent && _step == _Step.questions) {
      setState(() => _step = _Step.review);
      return;
    }
    _send();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = '';
    });
    try {
      final already = await (widget.submitter ??
          (a) =>
              AdsService.submitLead(widget.ad, widget.placement, a))(_answers);
      if (!mounted) return;
      setState(() {
        _already = already;
        _step = _Step.thanks;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() =>
          _error = e is ApiException ? e.message : 'Couldn’t send. Try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickDate(AdFormField f) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 100),
      lastDate: DateTime(now.year + 5),
    );
    if (d == null) return;
    String two(int n) => n.toString().padLeft(2, '0');
    setState(() {
      _text[f.key]?.text = '${d.year}-${two(d.month)}-${two(d.day)}';
      _fieldErrors[f.key] = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                  color: Colors.white38,
                  borderRadius: BorderRadius.circular(2))),
          _header(),
          Flexible(child: _body()),
        ]),
      ),
    );
  }

  Widget _header() {
    final name = _form?.businessName ?? widget.ad.businessName;
    final logo = _form?.businessLogo ?? widget.ad.businessLogo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 6),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(
              shape: BoxShape.circle, color: Color(0xFF1A1A1A)),
          clipBehavior: Clip.antiAlias,
          child: logo != null && logo.isNotEmpty
              ? AppImage(source: logo, fit: BoxFit.cover)
              : Center(
                  child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w700))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600)),
            const Text('Instant form · details filled in from InSync',
                style: TextStyle(color: Colors.white60, fontSize: 11.5)),
          ]),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
          icon: const InIcon(InIcons.close, size: 20, color: Colors.white),
        ),
      ]),
    );
  }

  Widget _body() {
    switch (_step) {
      case _Step.loading:
        return const Padding(
          padding: EdgeInsets.all(40),
          child: Center(
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white)),
        );
      case _Step.error:
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 12),
            TextButton(
                onPressed: _load,
                child: const Text('Try again',
                    style: TextStyle(color: AppColors.primary))),
          ]),
        );
      case _Step.questions:
        return _questions();
      case _Step.review:
        return _review();
      case _Step.thanks:
        return _thanks();
    }
  }

  Widget _questions() {
    final f = _form!;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        Text(f.headline,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        if (f.description != null && f.description!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(f.description!,
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
        ],
        const SizedBox(height: 14),
        for (final x in f.fields) ...[_field(x), const SizedBox(height: 12)],
        _consentRow(f),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error,
                style:
                    const TextStyle(color: AppColors.accent2, fontSize: 12.5)),
          ),
        const SizedBox(height: 12),
        _redButton(f.higherIntent ? 'Next' : 'Submit', _next),
      ],
    );
  }

  Widget _label(AdFormField x) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text('${x.label}${x.required ? '' : ' (optional)'}',
            style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
      );

  Widget _field(AdFormField x) {
    final err = _fieldErrors[x.key];
    if (x.type == 'choice') {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _label(x),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in x.options)
            ChoiceChip(
              label: Text(o),
              selected: _picked[x.key] == o,
              showCheckmark: false,
              selectedColor: AppColors.primary,
              backgroundColor: Colors.black,
              labelStyle: const TextStyle(color: Colors.white, fontSize: 13),
              side: BorderSide(
                  color:
                      _picked[x.key] == o ? AppColors.primary : Colors.white24),
              shape: const StadiumBorder(),
              onSelected: (_) => setState(() {
                _picked[x.key] = o;
                _fieldErrors[x.key] = null;
              }),
            ),
        ]),
        if (err != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(err,
                style: const TextStyle(color: AppColors.accent2, fontSize: 12)),
          ),
      ]);
    }
    final isDate = x.type == 'date';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _label(x),
      TextField(
        key: ValueKey('field-${x.key}'),
        controller: _text[x.key],
        readOnly: isDate,
        onTap: isDate ? () => _pickDate(x) : null,
        onChanged: (_) {
          if (_fieldErrors[x.key] != null) {
            setState(() => _fieldErrors[x.key] = null);
          }
        },
        keyboardType: switch (x.type) {
          'email' => TextInputType.emailAddress,
          'phone' => TextInputType.phone,
          _ => TextInputType.text,
        },
        maxLength: 300,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          counterText: '',
          isDense: true,
          hintText: isDate ? 'Pick a date' : 'Type here',
          hintStyle: const TextStyle(color: Colors.white38),
          errorText: err,
          suffixIcon: isDate
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child:
                      InIcon(InIcons.calendar, size: 16, color: Colors.white70))
              : null,
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Colors.white24)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.primary)),
          errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.accent2)),
          focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.accent2)),
        ),
      ),
    ]);
  }

  Widget _consentRow(AdLeadForm f) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            value: _consent,
            activeColor: AppColors.primary,
            side: const BorderSide(color: Colors.white54),
            onChanged: (v) => setState(() {
              _consent = v ?? false;
              if (_consent) _error = '';
            }),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(children: [
                Text(f.consentText,
                    style:
                        const TextStyle(color: Colors.white60, fontSize: 12)),
                if (f.privacyUrl != null &&
                    f.privacyUrl!.startsWith('https://'))
                  GestureDetector(
                    onTap: () => _open(f.privacyUrl!),
                    child: const Text(' Privacy policy',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            decoration: TextDecoration.underline)),
                  ),
              ]),
            ),
          ),
        ],
      );

  Widget _redButton(String label, VoidCallback onTap) => SizedBox(
        width: double.infinity,
        height: 46,
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary, shape: const StadiumBorder()),
          onPressed: _sending ? null : onTap,
          child: _sending
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white))
              : Text(label,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
        ),
      );

  Widget _review() {
    final f = _form!;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        const Text('Check your details',
            style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('${f.businessName} will get these answers.',
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 10),
        for (final x in f.fields)
          if (_valueOf(x).trim().isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Colors.white12))),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(x.label,
                        style: const TextStyle(
                            color: Colors.white54, fontSize: 12)),
                    const SizedBox(height: 2),
                    Text(_valueOf(x).trim(),
                        style: const TextStyle(color: Colors.white)),
                  ]),
            ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error,
                style:
                    const TextStyle(color: AppColors.accent2, fontSize: 12.5)),
          ),
        const SizedBox(height: 16),
        _redButton('Submit', _send),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed:
                _sending ? null : () => setState(() => _step = _Step.questions),
            child: const Text('Edit answers',
                style: TextStyle(color: Colors.white)),
          ),
        ),
      ],
    );
  }

  Widget _thanks() {
    final f = _form!;
    final link = thanksLink(f);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 56,
          height: 56,
          decoration: const BoxDecoration(
              color: AppColors.primary, shape: BoxShape.circle),
          child: const Center(
              child: InIcon(InIcons.check, size: 26, color: Colors.white)),
        ),
        const SizedBox(height: 14),
        Text(_already ? 'You’ve already sent this' : f.thanksHeadline,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
            _already
                ? '${f.businessName} already has your details.'
                : (f.thanksText?.isNotEmpty == true
                    ? f.thanksText!
                    : '${f.businessName} will be in touch soon.'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 13.5)),
        const SizedBox(height: 20),
        if (link != null) ...[
          _redButton(thanksLabel(f.thanksAction), () {
            Navigator.pop(context);
            _open(link);
          }),
          const SizedBox(height: 8),
        ],
        SizedBox(
          width: double.infinity,
          height: 46,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.white38),
                shape: const StadiumBorder()),
            onPressed: () => Navigator.pop(context),
            child: const Text('Done', style: TextStyle(color: Colors.white)),
          ),
        ),
      ]),
    );
  }
}
