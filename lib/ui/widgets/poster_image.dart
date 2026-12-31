import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../services/poster_cache_service.dart';
import '../../theme/app_theme.dart';

/// 统一海报/缩略图加载组件：
/// - 优先命中本地 300MB LRU 持久化缓存（`PosterCacheService`），0ms 离线秒开
/// - 支持多源候选海报 `fallbackUrls`：若首选图床 TLS 报错/403/404，自动无缝切下一张候选图
/// - 空或非法 URL 直接短路显示暗色占位
class V8PosterImage extends StatefulWidget {
  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/126.0 Safari/537.36',
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  final String imageUrl;
  final List<String> fallbackUrls;
  final BoxFit fit;
  final Alignment alignment;
  final bool showFallbackIcon;
  final double fallbackIconSize;

  const V8PosterImage({
    super.key,
    required this.imageUrl,
    this.fallbackUrls = const [],
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.showFallbackIcon = true,
    this.fallbackIconSize = 28,
  });

  @override
  State<V8PosterImage> createState() => _V8PosterImageState();
}

class _V8PosterImageState extends State<V8PosterImage> {
  File? _localFile;
  bool _loading = false;
  bool _failed = false;
  int _requestId = 0;

  List<String> get _candidates => PosterCacheService.instance.prioritizeUrls([
    widget.imageUrl,
    ...widget.fallbackUrls,
  ]);

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant V8PosterImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.fallbackUrls.length != widget.fallbackUrls.length) {
      _resolve();
    }
  }

  void _resolve() {
    final candidates = _candidates;
    if (candidates.isEmpty) {
      _localFile = null;
      _loading = false;
      _failed = true;
      return;
    }

    // 1. 同步检查本地持久化缓存（命中直接 0ms 出图）
    final cached = PosterCacheService.instance.findAnyCachedSync(candidates);
    if (cached != null) {
      _localFile = cached;
      _loading = false;
      _failed = false;
      return;
    }

    // 2. 异步顺次尝试多源候选图并落盘本地缓存
    final req = ++_requestId;
    _localFile = null;
    _loading = true;
    _failed = false;
    PosterCacheService.instance.resolveFromCandidates(candidates).then((file) {
      if (!mounted || req != _requestId) return;
      setState(() {
        _localFile = file;
        _loading = false;
        _failed = file == null;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final file = _localFile;
    if (file != null) {
      return Image.file(
        file,
        fit: widget.fit,
        alignment: widget.alignment,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }

    final candidates = _candidates;
    if (candidates.isEmpty) {
      return _fallback();
    }

    // 若缓存服务尚未 init（如单元测试环境），优雅降级为 CachedNetworkImage
    if (_failed && PosterCacheService.instance.cachedCount == 0 && !_loading) {
      return CachedNetworkImage(
        imageUrl: candidates.first,
        httpHeaders: V8PosterImage.defaultHeaders,
        fit: widget.fit,
        alignment: widget.alignment,
        fadeInDuration: const Duration(milliseconds: 160),
        placeholder: (_, __) => Container(color: TVBoxColors.surfaceHigh),
        errorWidget: (_, __, ___) => _fallback(),
      );
    }

    if (_loading) {
      return Container(color: TVBoxColors.surfaceHigh);
    }
    return _fallback();
  }

  Widget _fallback() {
    return Container(
      color: TVBoxColors.surfaceHigh,
      child: widget.showFallbackIcon
          ? Center(
              child: Icon(
                Icons.movie_outlined,
                color: TVBoxColors.textSecondary.withValues(alpha: 0.6),
                size: widget.fallbackIconSize,
              ),
            )
          : null,
    );
  }
}
