import '../../util/video_shrink.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../api/api_client.dart';
import '../../l10n.dart';
import '../../state/session.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'promote_widgets.dart';
import 'promotion_detail_screen.dart';

const _cardKinds = ['link', 'business', 'app', 'event', 'birthday'];

/// Create a promotion in four steps: what, details, audience & budget, pay.
class NewPromotionScreen extends StatefulWidget {
  const NewPromotionScreen({
    super.key,
    required this.session,
    this.kind,
    this.postId,
  });
  final Session session;
  final String? kind;
  final int? postId;

  @override
  State<NewPromotionScreen> createState() => _NewPromotionScreenState();
}

class _NewPromotionScreenState extends State<NewPromotionScreen> {
  Map<String, dynamic>? _o;
  String? _error;
  int _step = 0;
  String _kind = '';
  int? _postId;
  final _tag = TextEditingController();
  final _person = TextEditingController();
  final _name = TextEditingController();
  final _body = TextEditingController();
  final _link = TextEditingController(text: 'https://');
  String _cta = 'Learn more';
  XFile? _file;
  bool _fileIsVideo = false;
  final Set<String> _states = {};
  int _perDay = 0;
  int _days = 3;
  DateTime? _start;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _postId = widget.postId;
    _load();
  }

  @override
  void dispose() {
    for (final c in [_tag, _person, _name, _body, _link]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = (await widget.session.api.get('/promotions/options') as Map)
          .cast<String, dynamic>();
      if (!mounted) return;
      setState(() => _o = d);
      if (widget.kind != null && _kinds.any((k) => k['key'] == widget.kind))
        _choose(widget.kind!);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<Map<String, dynamic>> get _kinds => ((_o?['kinds'] as List?) ?? const [])
      .cast<Map>()
      .map((m) => m.cast<String, dynamic>())
      .toList();
  Map<String, dynamic>? get _k =>
      _kinds.where((k) => k['key'] == _kind).firstOrNull;
  int get _cpm => (_k?['cpm'] as num?)?.toInt() ?? 0;
  int get _min => (_k?['min_per_day'] as num?)?.toInt() ?? 1;
  int get _maxDays => (_o?['max_days'] as num?)?.toInt() ?? 30;
  Map<String, dynamic> get _me =>
      ((_o?['me'] as Map?) ?? const {}).cast<String, dynamic>();
  List<Map<String, dynamic>> get _posts => ((_o?['posts'] as List?) ?? const [])
      .cast<Map>()
      .map((m) => m.cast<String, dynamic>())
      .toList();

  void _choose(String k) {
    setState(() {
      _kind = k;
      _perDay = (_kinds.firstWhere((x) => x['key'] == k)['min_per_day'] as num)
          .toInt();
      if (k == 'birthday') {
        _cta = 'Send wishes';
        if (_body.text.isEmpty)
          _body.text = 'Wishing you a very happy birthday! 🎉';
      }
      if (k == 'event') _cta = 'Register';
      if (k == 'app') _cta = 'Download';
      _step = 1;
    });
  }

  bool get _linkOk =>
      RegExp(r'^https://[^\s/]+\.[^\s]+').hasMatch(_link.text.trim());
  bool get _detailsOk => switch (_kind) {
    'post' => _postId != null,
    'profile' => true,
    'tag' => _tag.text.trim().length >= 2,
    'birthday' =>
      _name.text.trim().length >= 2 &&
          _body.text.trim().isNotEmpty &&
          _start != null,
    _ =>
      _name.text.trim().length >= 2 && _body.text.trim().isNotEmpty && _linkOk,
  };
  bool get _budgetOk => _perDay >= _min && _days >= 1 && _days <= _maxDays;

  Future<void> _pickFile({required bool video}) async {
    final picker = ImagePicker();
    var f = video
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(
            source: ImageSource.gallery,
            maxWidth: 2000,
            imageQuality: 85,
          );
    // Videos are made smaller first, like in Community posts.
    if (f != null && video) f = await VideoShrink.run(f);
    if (f != null && mounted)
      setState(() {
        _file = f;
        _fileIsVideo = video;
      });
  }

  Future<void> _pickDate({required bool birthday}) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 89)),
      initialDate: _start ?? now,
    );
    if (d != null) setState(() => _start = d);
  }

  Future<void> _chooseStates(List<String> all) async {
    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StatePicker(all: all, selected: _states),
    );
    if (picked != null) {
      setState(() {
        _states
          ..clear()
          ..addAll(picked);
      });
    }
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = <String, String>{
        'kind': _kind,
        'per_day': '$_perDay',
        'days': '$_days',
        if (_start != null)
          'starts_on':
              '${_start!.year}-${_start!.month.toString().padLeft(2, '0')}-${_start!.day.toString().padLeft(2, '0')}',
        if (_kind == 'post') 'post_id': '$_postId',
        if (_kind == 'tag') 'tag_text': _tag.text.trim(),
        if (_cardKinds.contains(_kind)) ...{
          'advertiser': _name.text.trim(),
          'body': _body.text.trim(),
          if (_kind != 'birthday') ...{
            'link_url': _link.text.trim(),
            'cta_label': _cta,
          },
        },
        if (_kind == 'birthday' && _person.text.trim().isNotEmpty)
          'person': _person.text.trim(),
      };
      var i = 0;
      for (final s in _states) {
        f['audience_states[${i++}]'] = s;
      }
      final created = (await widget.session.api.uploadPicked(
        '/promotions',
        f,
        'unused',
        const [],
        extra: {
          if (_file != null && _cardKinds.contains(_kind)) 'media': _file!,
        },
      ) as Map).cast<String, dynamic>();
      final id = created['id'] as int;
      String? payError;
      if (_o?['payments_ready'] == true) {
        try {
          await payPromotion(widget.session, id);
        } on ApiException catch (e) {
          payError = e.message;
        } catch (_) {
          payError = t('Could not open the payment page. Try again.');
        }
      }
      if (!mounted) return;
      if (payError != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(payError)));
      }
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) =>
              PromotionDetailScreen(session: widget.session, id: id),
        ),
      );
    } on ApiException catch (e) {
      if (mounted)
        setState(() {
          _error = e.message;
          _busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    Widget body;
    if (o == null) {
      body = Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorBanner(_error!),
              )
            : const CircularProgressIndicator(),
      );
    } else if (o['enabled'] != true) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(t('Promotions open soon.'), textAlign: TextAlign.center),
        ),
      );
    } else {
      body = Column(
        children: [
          _Steps(step: _step),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (_step == 0) ..._whatStep(),
                if (_step == 1) ..._detailsStep(),
                if (_step == 2) ..._budgetStep(),
                if (_step == 3) ..._reviewStep(),
                if (_step > 0) ...[
                  const SizedBox(height: 22),
                  Text(
                    t('Preview'),
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.small,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _preview(),
                ],
              ],
            ),
          ),
          if (_step > 0) _bottomBar(),
        ],
      );
    }
    return PopScope(
      canPop: _step == 0 || _busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step--);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(t('Create promotion'))),
        body: CompactButtons(child: body),
      ),
    );
  }

  Widget _bottomBar() {
    final last = _step == 3;
    final ok = switch (_step) {
      1 => _detailsOk,
      2 => _budgetOk,
      _ => _me['has_mobile'] == true,
    };
    final pay = _o?['payments_ready'] == true;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            IconButton.outlined(
              onPressed: _busy ? null : () => setState(() => _step--),
              tooltip: t('Back'),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 10),
            if (_step >= 2)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      t('Total'),
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: AppText.xs,
                      ),
                    ),
                    Text(
                      rupees(_perDay * _days),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppText.title,
                      ),
                    ),
                  ],
                ),
              )
            else
              const Spacer(),
            Flexible(
              child: FilledButton(
                onPressed: !ok || _busy
                    ? null
                    : () {
                        if (last) {
                          _submit();
                        } else {
                          setState(() => _step++);
                        }
                      },
                child: Text(
                  last
                      ? (_busy
                            ? t('Opening payment…')
                            : pay
                            ? t('Pay {amount}', {
                                'amount': rupees(_perDay * _days),
                              })
                            : t('Save promotion'))
                      : t('Next'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _whatStep() => [
    Text(
      t('What do you want to promote?'),
      style: const TextStyle(
        fontSize: AppText.title,
        fontWeight: FontWeight.w800,
      ),
    ),
    const SizedBox(height: 12),
    for (final k in _kinds)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _choose(k['key'] as String),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.line),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.saffronSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      kindIcon[k['key']] ?? '📣',
                      style: const TextStyle(fontSize: AppText.section),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t(k['label'] as String),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          t(k['about'] as String),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: AppText.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
  ];

  InputDecoration _dec(String label, [String? hint]) =>
      InputDecoration(labelText: label, helperText: hint, helperMaxLines: 2);

  List<Widget> _detailsStep() {
    final title = Text(
      '${kindIcon[_kind]} ${t(_k?['label'] as String? ?? '')}',
      style: const TextStyle(
        fontSize: AppText.title,
        fontWeight: FontWeight.w800,
      ),
    );
    final gap = const SizedBox(height: 14);
    switch (_kind) {
      case 'post':
        return [
          title,
          gap,
          if (_posts.isEmpty)
            Text(
              t(
                'You have no published posts yet. Post something in Community first.',
              ),
              style: const TextStyle(color: AppColors.muted),
            )
          else
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [
                for (final p in _posts)
                  GestureDetector(
                    onTap: () => setState(() => _postId = p['id'] as int),
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: AppColors.saffronSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _postId == p['id']
                              ? AppColors.saffron
                              : AppColors.line,
                          width: _postId == p['id'] ? 3 : 1,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (p['thumb'] != null)
                            Image.network(
                              p['thumb'] as String,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(
                                p['body'] as String? ?? '',
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: AppText.xs),
                              ),
                            ),
                          if (p['is_video'] == true)
                            const Positioned(
                              top: 6,
                              right: 6,
                              child: Icon(
                                Icons.play_circle_fill_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          if (_postId == p['id'])
                            const Positioned(
                              bottom: 6,
                              right: 6,
                              child: CircleAvatar(
                                radius: 11,
                                backgroundColor: AppColors.saffron,
                                child: Icon(
                                  Icons.check,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        ];
      case 'profile':
        return [
          title,
          gap,
          Text(
            t(
              'People see a card with your photo, name and a View profile button that opens your profile so they can follow you.',
            ),
            style: const TextStyle(color: AppColors.muted),
          ),
        ];
      case 'tag':
        return [
          title,
          gap,
          TextField(
            controller: _tag,
            maxLength: 30,
            decoration: _dec(
              t('Your tag'),
              t(
                'Shows under your name on your profile while the promotion runs. Emoji welcome.',
              ),
            ).copyWith(hintText: '🎓 State topper 2026'),
            onChanged: (_) => setState(() {}),
          ),
        ];
      case 'birthday':
        return [
          title,
          gap,
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: _dec(
              t('Whose birthday?'),
              t('Their name as it should appear.'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          gap,
          TextField(
            controller: _person,
            decoration: _dec(
              t('Their member ID or @username (optional)'),
              t('Shows their photo and opens their profile.'),
            ),
          ),
          gap,
          _DateTile(
            label: t('Birthday date'),
            date: _start,
            onTap: () => _pickDate(birthday: true),
          ),
          gap,
          TextField(
            controller: _body,
            maxLines: 3,
            maxLength: 500,
            decoration: _dec(t('Your wish')),
            onChanged: (_) => setState(() {}),
          ),
          _MediaPicker(
            file: _file,
            isVideo: _fileIsVideo,
            allowVideo: false,
            onPick: _pickFile,
            onClear: () => setState(() => _file = null),
          ),
        ];
      default:
        return [
          title,
          gap,
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: _dec(
              _kind == 'business'
                  ? t('Business name')
                  : _kind == 'event'
                  ? t('Event or organiser name')
                  : t('Name shown on the ad'),
            ),
            onChanged: (_) => setState(() {}),
          ),
          gap,
          TextField(
            controller: _body,
            maxLines: 4,
            maxLength: 500,
            decoration: _dec(t('Text')),
            onChanged: (_) => setState(() {}),
          ),
          gap,
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            decoration: _dec(t('Link'), t('Starts with https://')),
            onChanged: (_) => setState(() {}),
          ),
          gap,
          DropdownButtonFormField<String>(
            initialValue: ((_o?['ctas'] as List?) ?? const []).contains(_cta)
                ? _cta
                : null,
            decoration: _dec(t('Button')),
            items: [
              for (final c
                  in ((_o?['ctas'] as List?) ?? const []).cast<String>())
                DropdownMenuItem(value: c, child: Text(t(c))),
            ],
            onChanged: (v) => setState(() => _cta = v ?? _cta),
          ),
          gap,
          _MediaPicker(
            file: _file,
            isVideo: _fileIsVideo,
            allowVideo: true,
            onPick: _pickFile,
            onClear: () => setState(() => _file = null),
          ),
        ];
    }
  }

  List<Widget> _budgetStep() {
    final states = ((_o?['states'] as List?) ?? const []).cast<String>();
    final views = _cpm > 0 ? (_perDay * 1000 / _cpm).floor() : 0;
    return [
      if (_kind != 'tag') ...[
        Text(
          t('Who should see it?'),
          style: const TextStyle(
            fontSize: AppText.title,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        _AudienceChoice(
          all: _states.isEmpty,
          onAll: () => setState(_states.clear),
          onChoose: () => _chooseStates(states),
        ),
        if (_states.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in _states)
                InputChip(
                  label: Text(
                    s,
                    style: const TextStyle(fontSize: AppText.small),
                  ),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onDeleted: () => setState(() => _states.remove(s)),
                ),
              ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 18),
                label: Text(t('Add')),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onPressed: () => _chooseStates(states),
              ),
            ],
          ),
        ],
        const SizedBox(height: 20),
      ],
      Text(
        t('Budget and dates'),
        style: const TextStyle(
          fontSize: AppText.title,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 12),
      _Stepper(
        label: _cpm > 0 ? t('Daily budget') : t('Price per day'),
        value: rupees(_perDay),
        hint: _cpm > 0
            ? t('Minimum {amount} a day', {'amount': rupees(_min)})
            : t('Fixed price'),
        onMinus: _cpm > 0 && _perDay > _min
            ? () => setState(
                () => _perDay = (_perDay - (_perDay > 200 ? 50 : 10)).clamp(
                  _min,
                  100000,
                ),
              )
            : null,
        onPlus: _cpm > 0
            ? () => setState(
                () => _perDay = (_perDay + (_perDay >= 200 ? 50 : 10)).clamp(
                  _min,
                  100000,
                ),
              )
            : null,
      ),
      if (_cpm > 0)
        Slider(
          value: _perDay.toDouble().clamp(
            _min.toDouble(),
            (_min * 20).toDouble(),
          ),
          min: _min.toDouble(),
          max: (_min * 20).toDouble(),
          divisions: 19 * 2,
          activeColor: AppColors.saffron,
          onChanged: (v) => setState(
            () => _perDay = ((v / 10).round() * 10).clamp(_min, 100000),
          ),
        ),
      const SizedBox(height: 8),
      _Stepper(
        label: t('Days'),
        value: '$_days',
        hint: t('1 to {n}', {'n': _maxDays}),
        onMinus: _days > 1 ? () => setState(() => _days--) : null,
        onPlus: _days < _maxDays ? () => setState(() => _days++) : null,
      ),
      if (_kind != 'birthday') ...[
        const SizedBox(height: 12),
        _DateTile(
          label: t('Start'),
          date: _start,
          empty: t('As soon as it is approved'),
          onTap: () => _pickDate(birthday: false),
          onClear: _start == null ? null : () => setState(() => _start = null),
        ),
      ],
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.saffronSoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            _Est(t('Total'), rupees(_perDay * _days)),
            if (_cpm > 0)
              _Est(t('About'), t('{n} views/day', {'n': count(views)})),
            if (_cpm > 0)
              _Est(t('Up to'), t('{n} views', {'n': count(views * _days)})),
          ],
        ),
      ),
    ];
  }

  List<Widget> _reviewStep() {
    final views = _cpm > 0 ? (_perDay * 1000 / _cpm).floor() * _days : 0;
    final pay = _o?['payments_ready'] == true;
    String date(DateTime d) => '${d.day}/${d.month}/${d.year}';
    return [
      Text(
        t('Review'),
        style: const TextStyle(
          fontSize: AppText.title,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 10),
      _ReviewRow(
        t('Promotion'),
        '${kindIcon[_kind]} ${t(_k?['label'] as String? ?? '')}',
      ),
      if (_kind != 'tag')
        _ReviewRow(
          t('Audience'),
          _states.isEmpty ? t('All of Bharat') : _states.join(', '),
        ),
      _ReviewRow(
        t('Budget'),
        '${rupees(_perDay)} × ${t('{n} days', {'n': _days})}',
      ),
      if (_cpm > 0)
        _ReviewRow(t('Estimated views'), t('up to {n}', {'n': count(views)})),
      _ReviewRow(
        t('Starts'),
        _start == null ? t('When approved') : date(_start!),
      ),
      _ReviewRow(t('Total'), rupees(_perDay * _days), strong: true),
      const SizedBox(height: 10),
      Text(
        t(
          'After you pay, the ABVP Connect team checks your promotion, usually within a day. If it is not approved, the full amount is refunded to you.',
        ),
        style: const TextStyle(color: AppColors.muted, fontSize: AppText.small),
      ),
      if (_me['has_mobile'] != true) ...[
        const SizedBox(height: 10),
        ErrorBanner(
          t(
            'Add your mobile number in Edit profile before paying; the payment page needs it.',
          ),
        ),
      ],
      if (!pay) ...[
        const SizedBox(height: 10),
        ErrorBanner(
          t(
            'Payments are not switched on yet. You can save this promotion and pay later.',
          ),
        ),
      ],
      if (pay && _o?['mode'] == 'sandbox') ...[
        const SizedBox(height: 10),
        Text(
          '🧪 ${t('Test mode: no real money is taken.')}',
          style: const TextStyle(
            color: AppColors.warn,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
      if (_error != null) ...[const SizedBox(height: 10), ErrorBanner(_error!)],
    ];
  }

  Widget _preview() {
    final me = _me;
    if (_kind == 'post') {
      final p = _posts.where((x) => x['id'] == _postId).firstOrNull;
      return PromoPreview(
        kind: 'post',
        name: me['name'] as String? ?? '',
        body: p?['body'] as String?,
        imageUrl: p?['thumb'] as String?,
        isVideo: p?['is_video'] == true,
        cta: p?['is_video'] == true ? t('Watch') : t('View post'),
      );
    }
    if (_kind == 'profile' || _kind == 'tag') {
      return PromoPreview(
        kind: _kind,
        name: me['name'] as String? ?? '',
        body: me['username'] != null
            ? '@${me['username']}'
            : me['member_id'] as String?,
        imageUrl: me['photo_url'] as String?,
        cta: _kind == 'profile' ? t('View profile') : null,
        tag: _tag.text.trim(),
      );
    }
    final media = _file == null
        ? null
        : (_fileIsVideo
              ? const ColoredBox(
                  color: Colors.black12,
                  child: Center(
                    child: Icon(
                      Icons.movie_rounded,
                      size: 40,
                      color: AppColors.muted,
                    ),
                  ),
                )
              : Image.file(File(_file!.path), fit: BoxFit.cover));
    return PromoPreview(
      kind: _kind,
      name: _kind == 'birthday'
          ? '🎂 ${t('Birthday wishes')}'
          : _name.text.trim(),
      body: _kind == 'birthday'
          ? [
              _name.text.trim(),
              _body.text.trim(),
            ].where((s) => s.isNotEmpty).join(' — ')
          : _body.text.trim(),
      imageWidget: media,
      isVideo: _fileIsVideo && _file != null,
      cta: _kind == 'birthday' ? t('Send wishes') : t(_cta),
      link: _linkOk ? _link.text.trim() : null,
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.step});
  final int step;
  @override
  Widget build(BuildContext context) {
    final names = [t('What'), t('Details'), t('Audience'), t('Pay')];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          for (var i = 0; i < 4; i++)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    height: 4,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: i <= step ? AppColors.saffron : AppColors.line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    names[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppText.xs,
                      fontWeight: i == step ? FontWeight.w800 : FontWeight.w500,
                      color: i == step ? AppColors.saffronInk : AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.hint,
    this.onMinus,
    this.onPlus,
  });
  final String label;
  final String value;
  final String hint;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.line),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                hint,
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: AppText.label,
                ),
              ),
            ],
          ),
        ),
        IconButton.outlined(
          onPressed: onMinus,
          icon: const Icon(Icons.remove_rounded),
        ),
        SizedBox(
          width: 72,
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppText.title,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        IconButton.outlined(
          onPressed: onPlus,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    ),
  );
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.label,
    required this.date,
    required this.onTap,
    this.empty,
    this.onClear,
  });
  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final String? empty;
  final VoidCallback? onClear;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          children: [
            const Icon(Icons.event_rounded, color: AppColors.saffron),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    date == null
                        ? (empty ?? t('Choose a date'))
                        : '${date!.day}/${date!.month}/${date!.year}',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: AppText.small,
                    ),
                  ),
                ],
              ),
            ),
            if (onClear != null)
              IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
          ],
        ),
      ),
    ),
  );
}

class _MediaPicker extends StatelessWidget {
  const _MediaPicker({
    required this.file,
    required this.isVideo,
    required this.allowVideo,
    required this.onPick,
    required this.onClear,
  });
  final XFile? file;
  final bool isVideo;
  final bool allowVideo;
  final Future<void> Function({required bool video}) onPick;
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) {
    if (file != null) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          isVideo ? Icons.movie_rounded : Icons.image_rounded,
          color: AppColors.saffron,
        ),
        title: Text(file!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: IconButton(
          onPressed: onClear,
          icon: const Icon(Icons.close_rounded),
        ),
      );
    }
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => onPick(video: false),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(t('Add photo')),
        ),
        if (allowVideo)
          OutlinedButton.icon(
            onPressed: () => onPick(video: true),
            icon: const Icon(Icons.video_library_outlined),
            label: Text(t('Add video')),
          ),
        Text(
          t('Optional · up to 50 MB'),
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: AppText.label,
          ),
        ),
      ],
    );
  }
}

class _Est extends StatelessWidget {
  const _Est(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: AppText.label,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: AppText.body,
          ),
        ),
      ],
    ),
  );
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow(this.k, this.v, {this.strong = false});
  final String k;
  final String v;
  final bool strong;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(k, style: const TextStyle(color: AppColors.muted)),
        ),
        Expanded(
          child: Text(
            v,
            style: TextStyle(
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              fontSize: strong ? 18 : 14,
              color: strong ? AppColors.saffronInk : null,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AudienceChoice extends StatelessWidget {
  const _AudienceChoice({
    required this.all,
    required this.onAll,
    required this.onChoose,
  });
  final bool all;
  final VoidCallback onAll;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    Widget option(
      bool on,
      IconData icon,
      String title,
      String sub,
      VoidCallback tap,
    ) => Expanded(
      child: Material(
        color: on ? AppColors.saffronSoft : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: on ? AppColors.saffron : AppColors.line,
                width: on ? 1.6 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: on ? AppColors.saffron : AppColors.muted),
                const SizedBox(height: 6),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  sub,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: AppText.label,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Row(
      children: [
        option(
          all,
          Icons.public_rounded,
          t('All of Bharat'),
          t('Every state'),
          onAll,
        ),
        const SizedBox(width: 10),
        option(
          !all,
          Icons.place_outlined,
          t('Choose states'),
          t('Only where you want'),
          onChoose,
        ),
      ],
    );
  }
}

class _StatePicker extends StatefulWidget {
  const _StatePicker({required this.all, required this.selected});
  final List<String> all;
  final Set<String> selected;

  @override
  State<_StatePicker> createState() => _StatePickerState();
}

class _StatePickerState extends State<_StatePicker> {
  late final Set<String> _picked = {...widget.selected};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final shown = widget.all
        .where((s) => s.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * .8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: false,
              decoration: InputDecoration(
                hintText: t('Search states'),
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final s = shown[i];
                return CheckboxListTile(
                  dense: true,
                  value: _picked.contains(s),
                  activeColor: AppColors.saffron,
                  title: Text(s),
                  onChanged: (v) => setState(
                    () => v == true ? _picked.add(s) : _picked.remove(s),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: CompactButtons(
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(_picked.clear),
                      child: Text(t('Clear')),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(context, _picked),
                        child: Text(
                          _picked.isEmpty
                              ? t('All of Bharat')
                              : t('Done ({n})', {'n': _picked.length}),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
