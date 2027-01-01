import 'package:flutter/material.dart';

import '../l10n.dart';
import '../api/api_client.dart';
import '../theme.dart';
import 'common.dart';
import 'motion.dart';

/// Loads data, shows a spinner, an error with Retry, or the content. Pull to refresh.
class Loader<T> extends StatefulWidget {
  const Loader({
    super.key,
    required this.load,
    required this.builder,
    this.skeleton = SkeletonKind.cards,
  });
  final Future<T> Function() load;

  /// The shape of the grey placeholder shown while it loads.
  final SkeletonKind skeleton;
  final Widget Function(
    BuildContext context,
    T data,
    Future<void> Function() reload,
  )
  builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = _data == null);
    try {
      final d = await widget.load();
      if (mounted) {
        setState(() {
          _data = d;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _data == null) return SkeletonList(kind: widget.skeleton);
    if (_data == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ErrorBanner(_error ?? t('Could not load.')),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _reload, child: Text(t('Try again'))),
        ],
      );
    }
    // Fade in once, when the data first arrives. A pull-to-refresh swaps the
    // content in place: cross-fading there showed the old and the new list on
    // top of each other for a moment, like a second refresh.
    final content = _FadeInOnce(
      child: widget.builder(context, _data as T, _reload),
    );
    // Inside another pull-to-refresh, let that one handle the pull, so only
    // one spinner shows.
    if (context.findAncestorWidgetOfExactType<RefreshIndicator>() != null) {
      return content;
    }
    return RefreshIndicator(
      color: AppColors.saffron,
      onRefresh: _reload,
      child: content,
    );
  }
}

class _FadeInOnce extends StatefulWidget {
  const _FadeInOnce({required this.child});
  final Widget child;

  @override
  State<_FadeInOnce> createState() => _FadeInOnceState();
}

class _FadeInOnceState extends State<_FadeInOnce>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _c, child: widget.child);
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}
