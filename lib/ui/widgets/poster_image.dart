import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 统一海报/缩略图加载组件：
/// - 空或非法 URL 直接短路显示暗色占位，避免无意义网络报错
/// - 附带常规浏览器 User-Agent，降低采集站图床防盗链拦截率
/// - 统一加载中与失败占位样式
class V8PosterImage extends StatelessWidget {
  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/537.36 (KHTML, like Gecko) '
        'Chrome/126.0 Safari/537.36',
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  final String imageUrl;
  final BoxFit fit;
  final Alignment alignment;
  final bool showFallbackIcon;
  final double fallbackIconSize;

  const V8PosterImage({
    super.key,
    required this.imageUrl,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.showFallbackIcon = true,
    this.fallbackIconSize = 28,
  });

  String get _normalizedUrl {
    final trimmed = imageUrl.trim();
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    return trimmed;
  }

  bool get _isValidUrl {
    final url = _normalizedUrl;
    return url.startsWith('http://') || url.startsWith('https://');
  }

  @override
  Widget build(BuildContext context) {
    if (!_isValidUrl) {
      return _fallback();
    }
    return CachedNetworkImage(
      imageUrl: _normalizedUrl,
      httpHeaders: defaultHeaders,
      fit: fit,
      alignment: alignment,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, __) => Container(color: TVBoxColors.surfaceHigh),
      errorWidget: (_, __, ___) => _fallback(),
    );
  }

  Widget _fallback() {
    return Container(
      color: TVBoxColors.surfaceHigh,
      child: showFallbackIcon
          ? Center(
              child: Icon(
                Icons.movie_outlined,
                color: TVBoxColors.textSecondary.withValues(alpha: 0.6),
                size: fallbackIconSize,
              ),
            )
          : null,
    );
  }
}
