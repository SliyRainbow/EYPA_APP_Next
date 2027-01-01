import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'http_send_web.dart' if (dart.library.io) 'http_send_io.dart';
export 'http_send_web.dart' if (dart.library.io) 'http_send_io.dart';
import 'json_decode_web.dart' if (dart.library.io) 'json_decode_io.dart';
export 'json_decode_web.dart' if (dart.library.io) 'json_decode_io.dart';

typedef JsonMap = Map<String, dynamic>;
typedef ApiErrorDecoder = ApiException Function(int statusCode, dynamic data);

class ApiException implements Exception {
  const ApiException(
    this.message, {
    this.statusCode,
    this.businessCode,
    this.errorCode,
  });
  final String message;
  final int? statusCode;
  final int? businessCode;
  final String? errorCode;
  @override
  String toString() => message;
}

/// REST requests never follow redirects with credentials in their body.
class ApiClient {
  ApiClient({
    http.Client? client,
    Uri? baseUri,
    this.jsonDecodeIsolateThreshold = defaultJsonDecodeIsolateThreshold,
  }) : client = client ?? http.Client(),
       baseUri =
           baseUri ??
           Uri.parse(
             const String.fromEnvironment(
               'EYPA_API_ORIGIN',
               defaultValue: 'https://next.eqmemory.cn/',
             ),
           ) {
    if (jsonDecodeIsolateThreshold < 0) {
      throw ArgumentError.value(
        jsonDecodeIsolateThreshold,
        'jsonDecodeIsolateThreshold',
        'Must be non-negative.',
      );
    }
    if (this.baseUri.scheme != 'https' ||
        this.baseUri.host.isEmpty ||
        this.baseUri.userInfo.isNotEmpty ||
        this.baseUri.hasQuery ||
        this.baseUri.hasFragment) {
      throw ArgumentError(
        'The API origin must be an HTTPS URL without credentials, query or fragment.',
      );
    }
  }

  final http.Client client;
  final Uri baseUri;
  final int jsonDecodeIsolateThreshold;

  Future<dynamic> get(String path, [Map<String, String>? query]) async =>
      (await exchange('GET', path, query: query)).data;

  Future<dynamic> post(String path, JsonMap body) async =>
      (await exchange('POST', path, body: body)).data;

  Future<ApiResponse> exchange(
    String method,
    String path, {
    Map<String, String>? query,
    JsonMap? body,
    Map<String, String>? form,
    Uint8List? rawBytes,
    String? contentType,
    Map<String, String> headers = const {},
    ApiErrorDecoder? decodeError,
  }) async {
    final payloadKinds =
        (body != null ? 1 : 0) +
        (form != null ? 1 : 0) +
        (rawBytes != null ? 1 : 0);
    if (payloadKinds > 1) {
      throw ArgumentError('Cannot combine JSON, form and raw byte payloads.');
    }
    final resolved = baseUri.resolve(path);
    final uri = query == null
        ? resolved
        : resolved.replace(queryParameters: query);
    if (uri.origin != baseUri.origin || uri.userInfo.isNotEmpty) {
      throw const ApiException('接口地址无效');
    }
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers.addAll({'Accept': 'application/json', ...headers});
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    } else if (form != null) {
      request.headers['Content-Type'] =
          'application/x-www-form-urlencoded; charset=utf-8';
      request.bodyBytes = utf8.encode(Uri(queryParameters: form).query);
    } else if (rawBytes != null) {
      request.headers['Content-Type'] =
          contentType ?? 'application/octet-stream';
      request.bodyBytes = rawBytes;
    }
    try {
      final response = await sendHttpRequest(
        client,
        request,
      ).timeout(const Duration(seconds: 30));
      final bytes = await readBounded(
        response.stream,
        8 * 1024 * 1024,
      ).timeout(const Duration(seconds: 30));
      dynamic data;
      final failed = response.statusCode < 200 || response.statusCode >= 300;
      if (bytes.isNotEmpty) {
        try {
          data = await decodeJsonBytes(
            bytes,
            isolateThreshold: jsonDecodeIsolateThreshold,
          );
        } on FormatException {
          if (!failed) {
            throw ApiException('服务器返回了无效数据', statusCode: response.statusCode);
          }
        }
      }
      if (failed) {
        throw decodeError?.call(response.statusCode, data) ??
            apiStatusError(response.statusCode);
      }
      return ApiResponse(data, Map.unmodifiable(response.headers));
    } on TimeoutException {
      throw const ApiException('连接超时，请重试');
    } on http.ClientException {
      throw const ApiException('无法连接服务器，请检查网络');
    }
  }

  /// Uploads a slice directly to a server-authorized HTTPS object-storage URL
  /// without forwarding site credentials or cookies, returning the response
  /// `ETag` header when present.
  Future<String?> putAuthorizedBytes(
    Uri uri,
    Uint8List bytes, {
    String method = 'PUT',
    Map<String, String> headers = const {},
  }) async {
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw const ApiException('直传存储地址无效');
    }
    const forbidden = {
      'authorization',
      'cookie',
      'content-length',
      'host',
      'x-euframe-csrf',
    };
    final request = http.Request(method, uri)..followRedirects = false;
    for (final entry in headers.entries) {
      if (!forbidden.contains(entry.key.toLowerCase())) {
        request.headers[entry.key] = entry.value;
      }
    }
    request.bodyBytes = bytes;
    try {
      final response = await sendHttpRequest(
        client,
        request,
      ).timeout(const Duration(seconds: 40));
      await readBounded(
        response.stream,
        512 * 1024,
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw apiStatusError(response.statusCode);
      }
      for (final entry in response.headers.entries) {
        if (entry.key.toLowerCase() == 'etag') {
          final value = entry.value.trim();
          return value.isEmpty ? null : value;
        }
      }
      return null;
    } on TimeoutException {
      throw const ApiException('图片上传超时，请重试');
    } on http.ClientException {
      throw const ApiException('图片直传失败，请检查网络');
    }
  }

  void close() => client.close();
}

ApiException apiStatusError(int status) => ApiException(switch (status) {
  400 || 422 => '请求无法处理，请检查输入',
  401 => '登录状态已失效，请重新登录',
  403 => '当前账号无权执行此操作或查看此内容',
  404 => '内容不存在或不可访问',
  409 => '数据已变化，请刷新后重试',
  410 => '操作已过期，请重新开始',
  413 => '上传内容超过允许大小',
  429 => '请求过于频繁，请稍后重试',
  >= 500 => '服务暂不可用，请稍后重试',
  _ => '请求未完成，请稍后重试',
}, statusCode: status);

class ApiResponse {
  const ApiResponse(this.data, this.headers);
  final dynamic data;
  final Map<String, String> headers;
}

/// Cancel the stream as soon as the limit is exceeded, before buffering it all.
Future<Uint8List> readBounded(Stream<List<int>> stream, int limit) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    if (builder.length + chunk.length > limit) {
      throw const ApiException('资源超过大小限制');
    }
    builder.add(chunk);
  }
  return builder.takeBytes();
}

JsonMap jsonObject(dynamic value) {
  if (value is! Map) throw const ApiException('服务器数据格式无效');
  return Map<String, dynamic>.from(value);
}
