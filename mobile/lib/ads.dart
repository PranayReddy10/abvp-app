import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'l10n.dart';
import 'links.dart';
import 'state/session.dart';
import 'util/open_link.dart';
import 'theme.dart';

/// Ads between Community posts and reels, set up in admin → Ads.
/// Your own sponsored posts come first; an empty slot is filled by Google
/// AdMob when that is switched on, otherwise the slot is skipped.
class AdConfig {
  AdConfig(this.json);
  final Map<String, dynamic> json;

  static final off = AdConfig({'enabled': false});

  bool get enabled => json['enabled'] == true;
  int get feedEvery => (json['feed_every'] as int?) ?? 5;
  int get reelsEvery => (json['reels_every'] as int?) ?? 4;

  /// 0: Google only fills a slot when no own ad or promotion is left;
  /// N: every Nth ad slot is a Google ad.
  int get googleEvery => (json['google_every'] as int?) ?? 0;
  List<Map<String, dynamic>> get ads =>
      ((json['ads'] as List?) ?? const []).cast<Map<String, dynamic>>();

  Map<String, dynamic> get _admob =>
      (json['admob'] as Map?)?.cast<String, dynamic>() ?? const {};

  /// The AdMob ad unit for this phone, or null when AdMob is off.
  String? admobUnit(String where) {
    if (kIsWeb || _admob['enabled'] != true) return null;
    final os = Platform.isIOS ? 'ios' : 'android';
    final id = _admob['${os}_$where'] as String?;
    return (id == null || id.isEmpty) ? null : id;
  }

  bool _googleMix(String where) => googleEvery > 0 && admobUnit(where) != null;

  /// True when slot [slot] goes to Google (admin: "every Nth ad slot").
  bool isGoogleSlot(String where, int slot) =>
      _googleMix(where) && (slot + 1) % googleEvery == 0;

  /// The sponsored post for slot [slot] (0, 1, 2…). Paid promotions come first
  /// (the server sends them first); each ad goes round once, then again while
  /// this person still has views left today (admin: "same ad to one person, at
  /// most"). When none is left, null: the slot goes to Google, or stays empty.
  Map<String, dynamic>? sponsored(String where, int slot) {
    if (!enabled || isGoogleSlot(where, slot)) return null;
    final list = ads
        .where((a) => a['placement'] == 'both' || a['placement'] == where)
        .where((a) => where == 'feed' || a['media_type'] == 'video')
        .toList();
    final queue = <Map<String, dynamic>>[];
    for (var round = 0; round < 20; round++) {
      final more = list.where((a) => ((a['left_today'] as int?) ?? 20) > round);
      if (more.isEmpty) break;
      queue.addAll(more);
    }
    // Slots given to Google before this one don't use up an ad.
    final i = _googleMix(where) ? slot - (slot + 1) ~/ googleEvery : slot;
    return i < queue.length ? {...queue[i], '_slot': slot} : null;
  }
}

class Ads {
  static AdConfig? _cached;
  static DateTime _at = DateTime(2000);
  static Future<AdConfig>? _loading;
  static bool _admobStarted = false;
  static final Set<String> _seen = {};
  static Session? _session;

  /// Loaded once every few minutes.
  static Future<AdConfig> load(Session session) {
    _session = session;
    if (_cached != null &&
        DateTime.now().difference(_at) < const Duration(minutes: 5)) {
      return Future.value(_cached);
    }
    return _loading ??= () async {
      try {
        final d = await session.api.get('/ads');
        _cached = d is Map ? AdConfig(d.cast<String, dynamic>()) : AdConfig.off;
      } catch (_) {
        _cached ??= AdConfig.off;
      }
      _at = DateTime.now();
      _loading = null;
      final c = _cached!;
      if (!_admobStarted &&
          (c.admobUnit('feed') != null || c.admobUnit('reels') != null)) {
        _admobStarted = true;
        unawaited(
          MobileAds.instance.initialize().then((_) {}, onError: (_) {}),
        );
      }
      return c;
    }();
  }

  /// Counts a view once per ad slot (so one person's views per day are known).
  static void seen(Session session, Map<String, dynamic> ad) {
    final id = ad['id'] as int;
    if (!_seen.add('$id:${ad['_slot'] ?? 0}')) return;
    session.api.post('/ads/$id/impression').catchError((_) => null);
  }

  /// A Google ad was shown or tapped (counted for admin insights).
  static void network(String placement, String event) {
    _session?.api
        .post('/ads/network', {'placement': placement, 'event': event})
        .catchError((_) => null);
  }

  static Future<void> open(Session session, Map<String, dynamic> ad) async {
    session.api.post('/ads/${ad['id']}/click').catchError((_) => null);
    final link = ad['link_url'] as String?;
    if (link == null || link.isEmpty) return;
    // An abvpconnect.org page the app has (Promote, new post, reels…): open it here.
    final uri = Uri.tryParse(link);
    if (uri != null && AbvpLinks.open(session, uri)) return;
    // Never send iPhone users to pay outside the app.
    if (uri != null &&
        uri.host.endsWith('abvpconnect.org') &&
        uri.path.startsWith('/promote')) {
      return;
    }
    await openLink(link);
  }
}

/// The ad slot after a Community post: a sponsored post (or Google on its
/// turn), else Google, else nothing.
class FeedAdSlot extends StatelessWidget {
  const FeedAdSlot({
    super.key,
    required this.session,
    required this.config,
    required this.slot,
  });
  final Session session;
  final AdConfig config;
  final int slot;

  @override
  Widget build(BuildContext context) {
    final ad = config.sponsored('feed', slot);
    if (ad != null) return SponsoredPostCard(session: session, ad: ad);
    final unit = config.admobUnit('feed');
    if (unit != null) return AdMobCard(unit: unit);
    return const SizedBox.shrink();
  }
}

class _AdHeader extends StatelessWidget {
  const _AdHeader(this.name, {this.light = false});
  final String name;
  final bool light;

  @override
  Widget build(BuildContext context) {
    final fg = light ? Colors.white : AppColors.ink;
    return Row(
      children: [
        CircleAvatar(
          radius: light ? 18 : 22,
          backgroundColor: AppColors.saffronSoft,
          child: Text(
            name.isEmpty ? 'A' : name.characters.first.toUpperCase(),
            style: const TextStyle(
              color: AppColors.saffronDeep,
              fontWeight: FontWeight.w800,
              fontSize: AppText.title,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontWeight: FontWeight.w800,
                  fontSize: AppText.body,
                ),
              ),
              Text(
                t('Sponsored'),
                style: TextStyle(
                  color: light ? Colors.white70 : AppColors.muted,
                  fontSize: AppText.label,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CtaButton extends StatelessWidget {
  const _CtaButton(this.label, this.onTap, {this.light = false});
  final String label;
  final VoidCallback onTap;
  final bool light;

  @override
  Widget build(BuildContext context) => Material(
    color: light ? AppColors.surface : AppColors.saffron,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          mainAxisSize: light ? MainAxisSize.min : MainAxisSize.max,
          children: [
            if (light)
              Text(
                t(label),
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w800,
                ),
              )
            else
              Expanded(
                child: Text(
                  t(label),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: AppText.body,
                  ),
                ),
              ),
            const SizedBox(width: 6),
            Icon(
              Icons.chevron_right_rounded,
              color: light ? Colors.black : Colors.white,
            ),
          ],
        ),
      ),
    ),
  );
}

/// A sponsored post in the feed, in the same card style as other posts.
class SponsoredPostCard extends StatefulWidget {
  const SponsoredPostCard({super.key, required this.session, required this.ad});
  final Session session;
  final Map<String, dynamic> ad;

  @override
  State<SponsoredPostCard> createState() => _SponsoredPostCardState();
}

class _SponsoredPostCardState extends State<SponsoredPostCard> {
  VideoPlayerController? _c;

  Map<String, dynamic> get ad => widget.ad;

  @override
  void initState() {
    super.initState();
    final url = ad['media_url'] as String?;
    if (ad['media_type'] == 'video' && url != null) {
      final c = VideoPlayerController.networkUrl(Uri.parse(url));
      _c = c;
      c
          .initialize()
          .then((_) {
            c.setLooping(true);
            c.setVolume(0);
            if (mounted) setState(() {});
          })
          .catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  void _visible(VisibilityInfo v) {
    if (v.visibleFraction >= 0.5) {
      Ads.seen(widget.session, ad);
      _c?.play();
    } else {
      _c?.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = ad['media_url'] as String?;
    final link = ad['link_url'] as String?;
    final c = _c;
    Widget? media;
    if (ad['media_type'] == 'image' && url != null) {
      media = Image.network(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    } else if (c != null) {
      media = AspectRatio(
        aspectRatio: c.value.isInitialized ? c.value.aspectRatio : 1,
        child: c.value.isInitialized
            ? VideoPlayer(c)
            : const ColoredBox(color: Colors.black12),
      );
    }
    return VisibilityDetector(
      key: ValueKey('ad-${ad['id']}-${identityHashCode(this)}'),
      onVisibilityChanged: _visible,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AdHeader(ad['advertiser'] as String? ?? ''),
              if ((ad['body'] as String?)?.isNotEmpty ?? false) ...[
                const SizedBox(height: 10),
                Text(
                  ad['body'] as String,
                  style: const TextStyle(fontSize: AppText.body, height: 1.45),
                ),
              ],
              if (media != null) ...[
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: link == null
                      ? null
                      : () => Ads.open(widget.session, ad),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 480),
                      child: media,
                    ),
                  ),
                ),
              ],
              if (link != null && link.isNotEmpty) ...[
                const SizedBox(height: 10),
                _CtaButton(
                  ad['cta_label'] as String? ?? 'Learn more',
                  () => Ads.open(widget.session, ad),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A Google AdMob native ad in the feed. Takes no space until an ad loads.
class AdMobCard extends StatefulWidget {
  const AdMobCard({super.key, required this.unit, this.dark = false});
  final String unit;
  final bool dark;

  @override
  State<AdMobCard> createState() => _AdMobCardState();
}

class _AdMobCardState extends State<AdMobCard> {
  NativeAd? _ad;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _ad = NativeAd(
      adUnitId: widget.unit,
      // No tracking: no "Allow tracking" prompt is needed on iPhone.
      request: const AdRequest(nonPersonalizedAds: true),
      listener: NativeAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _ready = true);
        },
        onAdImpression: (_) => Ads.network('feed', 'impression'),
        onAdClicked: (_) => Ads.network('feed', 'click'),
        onAdFailedToLoad: (ad, e) {
          // Shown in the Xcode / Android Studio console, so a missing ad can be explained.
          debugPrint(
            'AdMob ad ${widget.unit} did not load: ${e.code} ${e.message}',
          );
          ad.dispose();
          _ad = null;
        },
      ),
      nativeTemplateStyle: NativeTemplateStyle(
        templateType: TemplateType.medium,
        mainBackgroundColor: widget.dark ? Colors.black : AppColors.surface,
        cornerRadius: 14,
        callToActionTextStyle: NativeTemplateTextStyle(
          textColor: Colors.white,
          backgroundColor: AppColors.saffron,
          style: NativeTemplateFontStyle.bold,
          size: 15,
        ),
      ),
    )..load();
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_ready || ad == null) return const SizedBox.shrink();
    // Google's medium layout needs about 360 points; 400 left a gap, 320 cut off the button.
    if (widget.dark) {
      return Container(
        height: 366,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(16),
        ),
        child: AdWidget(ad: ad),
      );
    }
    // In the feed it looks like a post card: white with the same light border. The Google
    // view itself is not clipped (clipping its corners showed a black edge on phones);
    // the padding keeps it inside the rounded card instead.
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardLine),
        boxShadow: AppShadow.card,
      ),
      child: SizedBox(height: 366, child: AdWidget(ad: ad)),
    );
  }
}

/// A sponsored video between reels: full screen, "Sponsored", with its button.
class SponsoredReel extends StatefulWidget {
  const SponsoredReel({
    super.key,
    required this.session,
    required this.ad,
    required this.active,
    required this.muted,
  });
  final Session session;
  final Map<String, dynamic> ad;
  final bool active;
  final ValueNotifier<bool> muted;

  @override
  State<SponsoredReel> createState() => _SponsoredReelState();
}

class _SponsoredReelState extends State<SponsoredReel> {
  VideoPlayerController? _c;

  @override
  void initState() {
    super.initState();
    widget.muted.addListener(_volume);
    final url = widget.ad['media_url'] as String?;
    if (url == null) return;
    final c = VideoPlayerController.networkUrl(Uri.parse(url));
    _c = c;
    c
        .initialize()
        .then((_) {
          c.setLooping(true);
          _volume();
          if (mounted && widget.active) {
            c.play();
            Ads.seen(widget.session, widget.ad);
          }
          if (mounted) setState(() {});
        })
        .catchError((Object _) {});
  }

  void _volume() => _c?.setVolume(widget.muted.value ? 0 : 1);

  @override
  void didUpdateWidget(covariant SponsoredReel old) {
    super.didUpdateWidget(old);
    final c = _c;
    if (c == null || !c.value.isInitialized || old.active == widget.active) {
      return;
    }
    if (widget.active) {
      c.seekTo(Duration.zero);
      c.play();
      Ads.seen(widget.session, widget.ad);
    } else {
      c.pause();
    }
  }

  @override
  void dispose() {
    widget.muted.removeListener(_volume);
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final ad = widget.ad;
    final link = ad['link_url'] as String?;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (c != null && c.value.isInitialized)
          FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: c.value.size.width,
              height: c.value.size.height,
              child: VideoPlayer(c),
            ),
          )
        else
          const Center(child: CircularProgressIndicator(color: Colors.white)),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black54],
              stops: [0.55, 1],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 24,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _AdHeader(ad['advertiser'] as String? ?? '', light: true),
                if ((ad['body'] as String?)?.isNotEmpty ?? false) ...[
                  const SizedBox(height: 8),
                  Text(
                    ad['body'] as String,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppText.body,
                    ),
                  ),
                ],
                if (link != null && link.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _CtaButton(
                    ad['cta_label'] as String? ?? 'Learn more',
                    () => Ads.open(widget.session, ad),
                    light: true,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A Google AdMob ad between reels, on black, centred.
class AdMobReel extends StatelessWidget {
  const AdMobReel({super.key, required this.ad});
  final NativeAd ad;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Container(
          height: 366,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.cardLine),
            boxShadow: AppShadow.card,
          ),
          child: AdWidget(ad: ad),
        ),
      ),
    ),
  );
}

/// Loads AdMob ads ahead of time for reels, so a page is only added when an
/// ad is ready (no blank pages).
class ReelAdPool {
  ReelAdPool(this.unit, {this.onReady});
  final String unit;
  final VoidCallback? onReady;

  /// True after a few failures in a row: no ads are coming, so slots stop waiting.
  bool get gaveUp => _fails >= 3 && _ready.isEmpty && _loading == 0;
  final List<NativeAd> _ready = [];
  final List<NativeAd> _all = [];
  int _loading = 0;
  int _fails = 0;

  NativeAd? take() {
    if (_ready.isEmpty) {
      fill();
      return null;
    }
    final ad = _ready.removeAt(0);
    fill();
    return ad;
  }

  void fill() {
    // After a few failures in a row (no ads available), stop asking.
    while (_fails < 3 && _ready.length + _loading < 2) {
      _loading++;
      late final NativeAd ad;
      ad = NativeAd(
        adUnitId: unit,
        request: const AdRequest(nonPersonalizedAds: true),
        listener: NativeAdListener(
          onAdLoaded: (_) {
            _loading--;
            _fails = 0;
            _ready.add(ad);
            onReady?.call();
          },
          onAdImpression: (_) => Ads.network('reels', 'impression'),
          onAdClicked: (_) => Ads.network('reels', 'click'),
          onAdFailedToLoad: (a, e) {
            debugPrint(
              'AdMob reel ad $unit did not load: ${e.code} ${e.message}',
            );
            _loading--;
            _fails++;
            a.dispose();
            _all.remove(a);
          },
        ),
        nativeTemplateStyle: NativeTemplateStyle(
          templateType: TemplateType.medium,
          mainBackgroundColor: Colors.white,
          cornerRadius: 14,
          callToActionTextStyle: NativeTemplateTextStyle(
            textColor: Colors.white,
            backgroundColor: AppColors.saffron,
            style: NativeTemplateFontStyle.bold,
            size: 15,
          ),
        ),
      );
      _all.add(ad);
      ad.load();
    }
  }

  void dispose() {
    for (final a in _all) {
      a.dispose();
    }
    _all.clear();
    _ready.clear();
  }
}
