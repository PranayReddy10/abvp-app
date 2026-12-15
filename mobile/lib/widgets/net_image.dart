import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Photo links from our server carry a signature and an expiry that change
/// on every load, so the cache is keyed on the link without them. Everything
/// else (the file path, the "v" version) stays, so a changed photo is fetched
/// again. A photo seen once then opens instantly, even offline.
String imageCacheKey(String url) {
  final u = Uri.tryParse(url);
  if (u == null || !u.hasQuery) return url;
  final keep = Map.of(u.queryParameters)
    ..removeWhere((k, _) {
      final l = k.toLowerCase();
      return l == 'expires' || l == 'signature' || l.startsWith('x-amz-');
    });
  if (keep.isEmpty) {
    return u.replace(query: '').toString().replaceAll(RegExp(r'\?$'), '');
  }
  return u.replace(queryParameters: keep).toString();
}

/// An image provider with the disk cache, for avatars and backgrounds.
ImageProvider netImageProvider(String url, {int? decodeWidth}) {
  final p = CachedNetworkImageProvider(url, cacheKey: imageCacheKey(url));
  return decodeWidth == null
      ? p
      : ResizeImage(p, width: decodeWidth, policy: ResizeImagePolicy.fit);
}

/// A network image with the disk cache, decoded at about the size it is shown,
/// so long feeds stay smooth and use little memory.
class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fit,
    this.width,
    this.height,
    this.decodeWidth,
    this.placeholder,
    this.error,
    this.filterQuality = FilterQuality.medium,
  });
  final String url;
  final BoxFit? fit;
  final double? width;
  final double? height;

  /// Decode at this many pixels wide (null: work it out from the screen).
  final int? decodeWidth;
  final Widget? placeholder;
  final Widget? error;
  final FilterQuality filterQuality;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.maybeOf(context);
    final w =
        decodeWidth ??
        (((width != null && width!.isFinite)
                    ? width!
                    : (mq?.size.width ?? 400)) *
                (mq?.devicePixelRatio ?? 2))
            .round();
    return CachedNetworkImage(
      imageUrl: url,
      cacheKey: imageCacheKey(url),
      fit: fit,
      width: width,
      height: height,
      memCacheWidth: w,
      filterQuality: filterQuality,
      fadeInDuration: const Duration(milliseconds: 150),
      fadeOutDuration: Duration.zero,
      placeholder: placeholder == null ? null : (_, _) => placeholder!,
      errorWidget: (_, _, _) => error ?? const SizedBox.shrink(),
    );
  }
}
