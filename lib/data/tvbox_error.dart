import 'package:dio/dio.dart';

/// 归一化的源请求错误类型，供 UI 展示可读信息。
enum TvBoxErrorType { timeout, connection, http, parse, empty, unknown }

/// 统一的源错误。
class TvBoxError implements Exception {
  final TvBoxErrorType type;
  final String message;
  final String? sourceId;
  final int? statusCode;

  const TvBoxError(this.type, this.message, {this.sourceId, this.statusCode});

  /// 可读错误文案（中文）。
  String get friendly {
    switch (type) {
      case TvBoxErrorType.timeout:
        return '请求超时，请检查网络或稍后重试';
      case TvBoxErrorType.connection:
        return '网络连接失败';
      case TvBoxErrorType.http:
        return '源返回错误（$statusCode）';
      case TvBoxErrorType.parse:
        return '数据解析失败';
      case TvBoxErrorType.empty:
        return '该源暂无内容';
      case TvBoxErrorType.unknown:
        return '未知错误';
    }
  }

  @override
  String toString() =>
      'TvBoxError(${type.name}, $message${sourceId != null ? ", src=$sourceId" : ""})';
}

/// 把任意异常归一化为 [TvBoxError]。
TvBoxError normalizeError(Object e, {String? sourceId}) {
  if (e is TvBoxError) return e;
  if (e is DioException) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return TvBoxError(
          TvBoxErrorType.timeout,
          e.message ?? '',
          sourceId: sourceId,
        );
      case DioExceptionType.connectionError:
        return TvBoxError(
          TvBoxErrorType.connection,
          e.message ?? '',
          sourceId: sourceId,
        );
      case DioExceptionType.badResponse:
        return TvBoxError(
          TvBoxErrorType.http,
          e.response?.statusMessage ?? '',
          sourceId: sourceId,
          statusCode: e.response?.statusCode,
        );
      case DioExceptionType.cancel:
        return TvBoxError(TvBoxErrorType.unknown, '已取消', sourceId: sourceId);
      default:
        return TvBoxError(
          TvBoxErrorType.unknown,
          e.message ?? '',
          sourceId: sourceId,
        );
    }
  }
  if (e is FormatException) {
    return TvBoxError(TvBoxErrorType.parse, e.message, sourceId: sourceId);
  }
  return TvBoxError(TvBoxErrorType.unknown, e.toString(), sourceId: sourceId);
}
