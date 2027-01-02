import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

/// 局域网内支持 DLNA/UPnP AVTransport 投屏的电视/投影仪设备。
class DlnaDevice {
  final String id;
  final String name;
  final String host;
  final String location;
  final String avTransportControlUrl;

  const DlnaDevice({
    required this.id,
    required this.name,
    required this.host,
    required this.location,
    required this.avTransportControlUrl,
  });

  @override
  bool operator ==(Object other) =>
      other is DlnaDevice &&
      other.avTransportControlUrl == avTransportControlUrl;

  @override
  int get hashCode => avTransportControlUrl.hashCode;
}

String _extractXmlTag(String xml, String tag) {
  final m = RegExp(
    '<$tag(?:\\s[^>]*)?>([\\s\\S]*?)</$tag>',
    caseSensitive: false,
  ).firstMatch(xml);
  return m?.group(1)?.trim() ?? '';
}

/// 纯函数：解析 UPnP 设备描述 XML，提取 `friendlyName` 与 `AVTransport` 控制地址。
DlnaDevice? parseDlnaDeviceXml(String xmlText, String locationUrl) {
  try {
    final baseUri = Uri.parse(locationUrl);
    final friendlyName = _extractXmlTag(xmlText, 'friendlyName');

    String controlPath = '';
    final svcMatches = RegExp(
      r'<service\b[^>]*>([\s\S]*?)</service>',
      caseSensitive: false,
    ).allMatches(xmlText);
    for (final m in svcMatches) {
      final block = m.group(1) ?? '';
      final type = _extractXmlTag(block, 'serviceType');
      if (type.toLowerCase().contains('avtransport')) {
        controlPath = _extractXmlTag(block, 'controlURL');
        if (controlPath.isNotEmpty) break;
      }
    }
    if (controlPath.isEmpty) return null;

    final controlUri = baseUri.resolve(controlPath);
    final host = baseUri.host;
    return DlnaDevice(
      id: locationUrl,
      name: friendlyName.isNotEmpty ? friendlyName : host,
      host: host,
      location: locationUrl,
      avTransportControlUrl: controlUri.toString(),
    );
  } catch (_) {
    return null;
  }
}

/// 将 Duration 格式化为 DLNA `HH:MM:SS`。
String formatDlnaTime(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')}';
}

/// 解析 DLNA 返回的 `HH:MM:SS`（容错带小数秒）。
Duration parseDlnaTime(String raw) {
  final clean = raw.trim().split('.').first;
  final parts = clean.split(':');
  if (parts.length != 3) return Duration.zero;
  final h = int.tryParse(parts[0]) ?? 0;
  final m = int.tryParse(parts[1]) ?? 0;
  final s = int.tryParse(parts[2]) ?? 0;
  return Duration(hours: h, minutes: m, seconds: s);
}

String _xmlEscape(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// 构造标准 `DIDL-Lite` 元数据 XML（兼容小米电视、华为智慧屏与安卓投影仪）。
String buildDidlLiteMetadata({required String title, required String uri}) {
  final lower = uri.toLowerCase();
  final mime = lower.contains('.m3u8')
      ? 'application/x-mpegURL'
      : lower.contains('.mkv')
      ? 'video/x-matroska'
      : lower.contains('.flv')
      ? 'video/x-flv'
      : 'video/mp4';
  final safeTitle = _xmlEscape(title.isEmpty ? 'V8视听' : title);
  final safeUri = _xmlEscape(uri);
  return '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
      '<item id="0" parentID="-1" restricted="1">'
      '<dc:title>$safeTitle</dc:title>'
      '<upnp:class>object.item.videoItem</upnp:class>'
      '<res protocolInfo="http-get:*:$mime:*">$safeUri</res>'
      '</item>'
      '</DIDL-Lite>';
}

/// 纯 Dart DLNA/UPnP 投屏服务：SSDP 设备发现 + SOAP AVTransport 控制 + 离线片局域网 HTTP 暴露。
class DlnaCastService {
  static const _ssdpAddr = '239.255.255.250';
  static const _ssdpPort = 1900;
  static const _avTransportUrn = 'urn:schemas-upnp-org:service:AVTransport:1';

  final Dio _dio;
  HttpServer? _lanServer;
  Directory? _servedDir;

  DlnaCastService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 4),
              receiveTimeout: const Duration(seconds: 5),
              responseType: ResponseType.plain,
            ),
          );

  /// 扫描局域网内支持 DLNA/UPnP 投屏的电视、盒子与投影仪。
  Future<List<DlnaDevice>> discover({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final locations = <String>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0,
        reuseAddress: true,
      );
      socket.broadcastEnabled = true;

      final locationRegex = RegExp(
        r'^location\s*:\s*(.+)$',
        caseSensitive: false,
        multiLine: true,
      );
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        final text = utf8.decode(dg.data, allowMalformed: true);
        final match = locationRegex.firstMatch(text);
        if (match != null) {
          final loc = match.group(1)!.trim();
          if (loc.startsWith('http://') || loc.startsWith('https://')) {
            locations.add(loc);
          }
        }
      });

      final target = InternetAddress(_ssdpAddr);
      void sendSearch(String st) {
        final msg =
            'M-SEARCH * HTTP/1.1\r\n'
            'HOST: $_ssdpAddr:$_ssdpPort\r\n'
            'MAN: "ssdp:discover"\r\n'
            'MX: 2\r\n'
            'ST: $st\r\n\r\n';
        try {
          socket?.send(utf8.encode(msg), target, _ssdpPort);
        } catch (_) {}
      }

      // 双查询（AVTransport + MediaRenderer）并在 400ms 后补发一次防 UDP 丢包
      sendSearch(_avTransportUrn);
      sendSearch('urn:schemas-upnp-org:device:MediaRenderer:1');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      sendSearch(_avTransportUrn);
      sendSearch('urn:schemas-upnp-org:device:MediaRenderer:1');

      await Future<void>.delayed(timeout);
      await sub.cancel();
    } catch (_) {
      // 局域网权限未授权或网络异常时优雅返回空列表
    } finally {
      socket?.close();
    }

    if (locations.isEmpty) return const [];

    final devices = await Future.wait(
      locations.map((loc) async {
        try {
          final resp = await _dio.get<String>(loc);
          final body = resp.data ?? '';
          if (body.isEmpty) return null;
          return parseDlnaDeviceXml(body, loc);
        } catch (_) {
          return null;
        }
      }),
    );

    final seen = <String>{};
    final result = <DlnaDevice>[];
    for (final d in devices) {
      if (d != null && seen.add(d.avTransportControlUrl)) {
        result.add(d);
      }
    }
    result.sort((a, b) => a.name.compareTo(b.name));
    return result;
  }

  /// 将本机已下载的离线文件通过局域网 HTTP 暴露，返回电视可访问的 `http://<lanIp>:<port>/<fileName>`。
  Future<String?> exposeLocalFileForLan(String localFilePath) async {
    final file = File(localFilePath);
    if (!file.existsSync()) return null;
    final lanIp = await _findLanIpv4();
    if (lanIp == null) return null;

    _servedDir = file.parent;
    if (_lanServer == null) {
      _lanServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _lanServer!.listen(_handleLanMediaRequest, onError: (_) {});
    }
    final name = Uri.encodeComponent(p.basename(file.path));
    return 'http://$lanIp:${_lanServer!.port}/$name';
  }

  Future<String?> _findLanIpv4() async {
    try {
      final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      String? fallback;
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') || ip.startsWith('10.')) {
            return ip;
          }
          if (!ip.startsWith('169.254.')) {
            fallback ??= ip;
          }
        }
      }
      return fallback;
    } catch (_) {
      return null;
    }
  }

  Future<void> _handleLanMediaRequest(HttpRequest req) async {
    try {
      final dir = _servedDir;
      if (dir == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final relName = Uri.decodeComponent(
        req.uri.path.replaceFirst(RegExp(r'^/+'), ''),
      );
      if (relName.isEmpty || relName.contains('..') || relName.contains('/')) {
        req.response.statusCode = HttpStatus.forbidden;
        await req.response.close();
        return;
      }
      final target = File(p.join(dir.path, relName));
      if (!target.existsSync()) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }
      final lower = relName.toLowerCase();
      if (lower.endsWith('.m3u8')) {
        req.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
          charset: 'utf-8',
        );
      } else if (lower.endsWith('.ts')) {
        req.response.headers.contentType = ContentType('video', 'mp2t');
      } else if (lower.endsWith('.mp4')) {
        req.response.headers.contentType = ContentType('video', 'mp4');
      } else {
        req.response.headers.contentType = ContentType.binary;
      }
      req.response.headers.set('Accept-Ranges', 'bytes');
      final totalLen = await target.length();
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        final spec = rangeHeader.substring(6).split('-');
        final start = int.tryParse(spec[0]) ?? 0;
        final end = (spec.length > 1 && spec[1].isNotEmpty)
            ? (int.tryParse(spec[1]) ?? (totalLen - 1))
            : (totalLen - 1);
        final clampedEnd = end.clamp(start, totalLen - 1);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$clampedEnd/$totalLen',
        );
        req.response.headers.contentLength = clampedEnd - start + 1;
        await req.response.addStream(target.openRead(start, clampedEnd + 1));
      } else {
        req.response.headers.contentLength = totalLen;
        await req.response.addStream(target.openRead());
      }
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  /// 推送视频到目标电视并开始播放（支持同步起始进度）。
  Future<void> castMedia(
    DlnaDevice device, {
    required String uri,
    required String title,
    int startSeconds = 0,
  }) async {
    try {
      await stop(device);
    } catch (_) {}

    final meta = buildDidlLiteMetadata(title: title, uri: uri);
    await _soapAction(
      device,
      action: 'SetAVTransportURI',
      bodyXml:
          '<InstanceID>0</InstanceID>'
          '<CurrentURI>${_xmlEscape(uri)}</CurrentURI>'
          '<CurrentURIMetaData>${_xmlEscape(meta)}</CurrentURIMetaData>',
    );
    await play(device);

    if (startSeconds > 5) {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      try {
        await seek(device, Duration(seconds: startSeconds));
      } catch (_) {}
    }
  }

  Future<void> play(DlnaDevice device) => _soapAction(
    device,
    action: 'Play',
    bodyXml: '<InstanceID>0</InstanceID><Speed>1</Speed>',
  );

  Future<void> pause(DlnaDevice device) => _soapAction(
    device,
    action: 'Pause',
    bodyXml: '<InstanceID>0</InstanceID>',
  );

  Future<void> stop(DlnaDevice device) => _soapAction(
    device,
    action: 'Stop',
    bodyXml: '<InstanceID>0</InstanceID>',
  );

  Future<void> seek(DlnaDevice device, Duration target) => _soapAction(
    device,
    action: 'Seek',
    bodyXml:
        '<InstanceID>0</InstanceID>'
        '<Unit>REL_TIME</Unit>'
        '<Target>${formatDlnaTime(target)}</Target>',
  );

  /// 查询电视端当前播放进度与总时长。
  Future<({Duration position, Duration duration})?> getPositionInfo(
    DlnaDevice device,
  ) async {
    try {
      final respXml = await _soapAction(
        device,
        action: 'GetPositionInfo',
        bodyXml: '<InstanceID>0</InstanceID>',
      );
      final relText = _extractXmlTag(respXml, 'RelTime');
      final durText = _extractXmlTag(respXml, 'TrackDuration');
      if (relText.isEmpty && durText.isEmpty) return null;
      return (
        position: parseDlnaTime(relText),
        duration: parseDlnaTime(durText),
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> _soapAction(
    DlnaDevice device, {
    required String action,
    required String bodyXml,
  }) async {
    final envelope =
        '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body>'
        '<u:$action xmlns:u="$_avTransportUrn">$bodyXml</u:$action>'
        '</s:Body>'
        '</s:Envelope>';
    final resp = await _dio.post<String>(
      device.avTransportControlUrl,
      data: envelope,
      options: Options(
        headers: {
          'Content-Type': 'text/xml; charset="utf-8"',
          'SOAPACTION': '"$_avTransportUrn#$action"',
        },
      ),
    );
    return resp.data ?? '';
  }

  Future<void> dispose() async {
    try {
      await _lanServer?.close(force: true);
    } catch (_) {}
    _lanServer = null;
    _servedDir = null;
    _dio.close(force: true);
  }
}
