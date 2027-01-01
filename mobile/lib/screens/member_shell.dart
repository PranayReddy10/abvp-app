import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../widgets/announcement_banner.dart';
import '../state/session.dart';
import '../theme.dart';
import '../widgets/kit.dart';
import 'feed_screen.dart';
import 'guide/guide_hub.dart';
import 'conference/conference.dart';
import 'profile_screen.dart';
import 'reels_screen.dart';
import '../util/open_link.dart';
import '../analytics.dart';
import '../l10n.dart';

/// Approved members: Home, Community, Reels, Live (when admin turns it on), Me.
class MemberShell extends StatefulWidget {
  const MemberShell({super.key, required this.session});
  final Session session;

  @override
  State<MemberShell> createState() => _MemberShellState();
}

class _MemberShellState extends State<MemberShell> {
  int _tab = 0;
  final _banner = ValueNotifier(false);
  // Back in the app: fetch the latest announcement banner.
  late final _life = AppLifecycleListener(
    onResume: () => widget.session.loadSiteStatus(),
  );

  // Live link, banner and logo can change while the app stays open.
  late final Timer _poll = Timer.periodic(const Duration(minutes: 1), (_) {
    // Nothing may disturb a stream that is playing.
    if (!_watching) widget.session.loadSiteStatus();
  });
  bool _watching = false;

  @override
  void dispose() {
    _poll.cancel();
    _life.dispose();
    _banner.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _life;
    _poll;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => maybeOpenGuide(context, widget.session),
    );
  }

  // One id per app run: each phone counts once among the viewers.
  static final _device = List.generate(
    16,
    (_) => '0123456789abcdefghijklmnopqrstuvwxyz'[Random.secure().nextInt(36)],
  ).join();

  Future<int?> _viewers() async {
    try {
      final r = await widget.session.api.post('/live/ping', {
        'device': 'app-$_device',
      });
      return (r as Map?)?['viewers'] as int?;
    } catch (_) {
      return null;
    }
  }

  /// Plays the stream inside the app; a channel's /live page opens YouTube.
  /// Checks the server first, so a link changed in admin plays straight away.
  Future<void> _openLive() async {
    await widget.session.loadSiteStatus().timeout(
      const Duration(seconds: 4),
      onTimeout: () {},
    );
    if (!mounted) return;
    final live = widget.session.live;
    if (live == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t('The live stream has ended.'))));
      return;
    }
    final id = live['video_id'] as String?;
    final url = live['url'] as String;
    if (id == null) {
      openLink(url);
      return;
    }
    _watching = true;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            YouTubeScreen(id: id, url: url, live: true, viewers: _viewers),
      ),
    );
    _watching = false;
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      // The national conference first: delegate side, my seva, the whole team.
      ConferenceHome(
        session: widget.session,
        onOpenCommunity: () => setState(() => _tab = 1),
      ),
      FeedScreen(session: widget.session),
      ProfileScreen(session: widget.session),
    ];

    return Scaffold(
      extendBody: true,
      body: Column(
        children: [
          AnnouncementBanner(session: widget.session, visible: _banner),
          Expanded(
            child: ValueListenableBuilder<bool>(
              valueListenable: _banner,
              // The banner already sits below the status bar.
              builder: (context, shown, child) => MediaQuery.removePadding(
                context: context,
                removeTop: shown,
                child: child!,
              ),
              child: RangoliGround(
                child: Theme(
                  data: Theme.of(context)
                      .copyWith(scaffoldBackgroundColor: Colors.transparent),
                  child: FadeIndexedStack(index: _tab, children: pages),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: widget.session,
        builder: (context, _) {
          final live = widget.session.live;
          // Menu buttons: tabs switch the page, Reels and Live open full screen.
          final menu = <(String, IconData, String)>[
            ('home', Icons.home_rounded, tr('nav.home')),
            ('community', Icons.forum_rounded, tr('nav.community')),
            ('post', Icons.add_rounded, t('New post')),
            ('reels', Icons.slow_motion_video_rounded, t('Reels')),
            if (live != null) ('live', Icons.live_tv_rounded, t('Live')),
            ('me', Icons.person_rounded, tr('nav.me')),
          ];
          const tabs = {'home': 0, 'community': 1, 'me': 2};
          final at = menu.indexWhere((m) => tabs[m.$1] == _tab);
          return FloatingNavBar(
            index: at,
            dots: {
              for (var i = 0; i < menu.length; i++)
                if (menu[i].$1 == 'live') i,
            },
            accent: {
              for (var i = 0; i < menu.length; i++)
                if (menu[i].$1 == 'post') i,
            },
            onTap: (i) {
              final key = menu[i].$1;
              final tab = tabs[key];
              if (tab != null) {
                setState(() => _tab = tab);
                Analytics.screen(const ['Home', 'Community', 'Me'][tab]);
              } else if (key == 'post') {
                Analytics.screen('New post');
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ComposeScreen(session: widget.session),
                  ),
                );
              } else if (key == 'reels') {
                Analytics.screen('Reels');
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ReelsScreen(session: widget.session),
                  ),
                );
              } else if (live != null) {
                Analytics.screen('Live');
                _openLive();
              }
            },
            items: [for (final m in menu) (m.$2, m.$3)],
          );
        },
      ),
    );
  }
}
