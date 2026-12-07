import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

typedef UiNetworkPlaceholderBuilder = Widget Function(
    BuildContext context, String imageUrl);

typedef UiNetworkErrorBuilder = Widget Function(
    BuildContext context, String imageUrl, Object error);

/// 统一封装的网络图片组件。
class UiNetworkImage extends StatelessWidget {
  const UiNetworkImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = 6.0,
    this.httpHeaders,
    this.cacheKey,
    this.alignment = Alignment.center,
    this.fadeInDuration = Duration.zero,
    this.fadeOutDuration = Duration.zero,
    this.placeholderBuilder,
    this.errorBuilder,
    this.imageBuilder,
    this.clip = true,
  });

  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final double borderRadius;
  final Map<String, String>? httpHeaders;
  final String? cacheKey;
  final Alignment alignment;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final UiNetworkPlaceholderBuilder? placeholderBuilder;
  final UiNetworkErrorBuilder? errorBuilder;
  final Widget Function(BuildContext context, ImageProvider imageProvider)?
      imageBuilder;
  final bool clip;

  double get _placeholderIconSize {
    final dims = <double>[
      if (width != null) width!,
      if (height != null) height!,
    ];
    if (dims.isEmpty) return 20;
    final minDim = dims.reduce((a, b) => a < b ? a : b);
    return (minDim * 0.6).clamp(10.0, 20.0);
  }

  Widget _defaultPlaceholder() => Container(
        width: width,
        height: height,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFEEF2F7),
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: Icon(
          CupertinoIcons.photo,
          color: Colors.grey,
          size: _placeholderIconSize,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final image = CachedNetworkImage(
      imageUrl: imageUrl,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      fadeInDuration: fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      httpHeaders: httpHeaders,
      cacheKey: cacheKey ?? imageUrl,
      imageBuilder: imageBuilder,
      placeholder: (ctx, url) =>
          placeholderBuilder?.call(ctx, url) ?? _defaultPlaceholder(),
      errorWidget: (ctx, url, error) =>
          errorBuilder?.call(ctx, url, error) ?? _defaultPlaceholder(),
    );
    if (!clip) return image;
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: image,
    );
  }
}
