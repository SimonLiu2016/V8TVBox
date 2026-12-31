import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// 主窗口原生交互服务（无标题栏窗口拖拽、双击缩放）。
class WindowService {
  static const MethodChannel _channel = MethodChannel('com.v8en.tv/window');

  static Future<void> startDrag() async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('startDrag');
    } catch (_) {
      // 测试环境或非支持平台静默忽略
    }
  }

  static Future<void> toggleZoom() async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('toggleZoom');
    } catch (_) {
      // 静默忽略
    }
  }

  /// 读取 macOS 系统 HTTP/HTTPS 代理（格式 `host:port`，未开启返回 null）。
  static Future<String?> getSystemProxy() async {
    if (!Platform.isMacOS) return null;
    try {
      final proxy = await _channel.invokeMethod<String>('getSystemProxy');
      if (proxy == null || proxy.trim().isEmpty) return null;
      return proxy.trim();
    } catch (_) {
      return null;
    }
  }
}
