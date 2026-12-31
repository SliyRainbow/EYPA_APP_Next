import 'dart:async';
import 'package:http/http.dart' as http;
import '../../core/downloads/download_gateway.dart';
import '../../core/media/media_gateway.dart';
import '../../core/network/api_client.dart';
import '../../domain/models/download_request.dart';
import 'next_client.dart';
import 'next_credentials.dart';
import 'next_error.dart';
import 'next_response.dart';

// `transport` is a public constructor option while the implementation keeps
// ownership private so it can close the client when the gateway is disposed.
// ignore_for_file: prefer_initializing_formals

class NextMediaGateway
    implements
        MediaGateway,
        ImageMediaGateway,
        WarmableMediaGateway,
        DownloadGateway {
  NextMediaGateway(this.client, {http.Client? transport})
    : _transport = transport;
  final NextClient client;
  final http.Client? _transport;
  NextCookie? _cookie;
  Future<void>? _preparing;
  int _revision = 0;

  int? _asset(String source) {
    if (source.startsWith('eypa-asset:')) {
      return identifier(source.substring(11));
    }
    final uri = client.api.baseUri.resolve(source);
    if (uri.origin != client.api.baseUri.origin) return null;
    final match = RegExp(
      r'^/api/v1/media/([0-9]+)/content$',
    ).firstMatch(uri.path);
    return match == null ? null : identifier(match[1]);
  }

  Uri _uri(String source, {bool signed = false}) {
    final uri = client.api.baseUri.resolve(
      source.startsWith('//') ? 'https:$source' : source,
    );
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        (!signed && uri.hasQuery)) {
      throw const ApiException('媒体地址无效');
    }
    return uri;
  }

  @override
  String keyFor(String source) {
    final uri = Uri.tryParse(source);
    if (uri == null ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty) {
      throw const ApiException('媒体地址无效');
    }
    final asset = _asset(source);
    return asset == null ? _uri(source).toString() : 'asset:$asset';
  }

  Future<void> _session() {
    if (_cookie != null) return Future.value();
    final existing = _preparing;
    if (existing != null) return existing;
    late final Future<void> pending;
    pending = _establish().whenComplete(() {
      if (identical(_preparing, pending)) _preparing = null;
    });
    return _preparing = pending;
  }

  Future<void> _establish() async {
    final revision = _revision;
    final response = await client.api.exchange(
      'GET',
      '/api/v1/media/session',
      decodeError: nextApiError,
    );
    if (revision != _revision) throw const ApiException('登录状态已改变');
    _acceptCookie(response.headers);
    if (_cookie == null) throw const ApiException('媒体会话建立失败，请稍后重试');
  }

  void _acceptCookie(Map<String, String> headers) {
    final cookies = NextCookie.parse(
      headers['set-cookie'] ?? '',
      client.api.baseUri,
    );
    final cookie = cookies
        .where(
          (value) =>
              value.name == 'euframe_media' &&
              value.httpOnly &&
              value.path == '/',
        )
        .firstOrNull;
    if (cookie != null) _cookie = cookie;
  }

  void _check(int owner, int revision) {
    if (owner != client.session.generation || revision != _revision) {
      throw const ApiException('登录状态已改变');
    }
  }

  Map<String, String> _browserMediaHeaders(
    Uri target, {
    bool includeCookie = true,
  }) {
    final sameOrigin = target.origin == client.api.baseUri.origin;
    final sameSiteMedia = _cookie?.appliesTo(target) ?? false;
    return {
      if (sameOrigin || sameSiteMedia) 'Origin': client.api.baseUri.origin,
      if (sameOrigin || sameSiteMedia)
        'Referer': '${client.api.baseUri.origin}/',
      if (includeCookie && sameSiteMedia)
        'Cookie': 'euframe_media=${_cookie!.value}',
    };
  }

  Map<String, String> _grantTransportHeaders(
    int asset,
    Uri target,
    JsonMap rawHeaders,
    bool includeCredentials,
  ) {
    final sameOriginContent =
        target.origin == client.api.baseUri.origin &&
        target.path == '/api/v1/media/$asset/content';
    final ticketAuth = rawHeaders['Authorization'];
    final headers = <String, String>{};
    if (sameOriginContent &&
        ticketAuth is String &&
        ticketAuth.startsWith('Bearer ') &&
        !RegExp(r'[\r\n\x00]').hasMatch(ticketAuth)) {
      headers['Authorization'] = ticketAuth;
    }
    headers.addAll(
      _browserMediaHeaders(target, includeCookie: includeCredentials),
    );
    return headers;
  }

  Future<(Uri, Map<String, String>, Duration)> _issueGrant(
    int asset, {
    required String purpose,
    int? articleId,
  }) async {
    final owner = client.session.generation, revision = _revision;
    await _session();
    _check(owner, revision);
    final ready = await client.session.readyCredential();
    _check(owner, revision);
    final requestHeaders = <String, String>{
      ...client.headers(ready, method: 'POST'),
      if (_cookie != null) 'Cookie': 'euframe_media=${_cookie!.value}',
    };
    final response = await client.api.exchange(
      'POST',
      '/api/v1/media/$asset/grants',
      body: {
        'purpose': purpose,
        if (articleId != null && articleId > 0) 'articleId': articleId,
      },
      headers: requestHeaders,
      decodeError: nextApiError,
    );
    _check(owner, revision);
    _acceptCookie(response.headers);
    final data = jsonObject(nextData(response.data));
    final expires = DateTime.tryParse('${data['expiresAt']}');
    if (expires == null || !expires.isAfter(DateTime.now().toUtc())) {
      throw ApiException(purpose == 'DOWNLOAD' ? '下载授权已过期' : '媒体授权响应无效');
    }
    final target = _uri('${data['url']}', signed: true);
    if (target.origin == client.api.baseUri.origin &&
        target.path != '/api/v1/media/$asset/content') {
      throw ApiException(purpose == 'DOWNLOAD' ? '下载授权地址无效' : '媒体授权地址无效');
    }
    final includeCredentials = '${data['credentials'] ?? ''}' == 'include';
    if (includeCredentials &&
        target.origin != client.api.baseUri.origin &&
        !(_cookie?.appliesTo(target) ?? false)) {
      throw const ApiException('媒体网关域名不在授权范围内');
    }
    final transportHeaders = _grantTransportHeaders(
      asset,
      target,
      objectOrEmpty(data['headers']),
      includeCredentials,
    );
    return (
      target,
      transportHeaders,
      expires.difference(DateTime.now().toUtc()),
    );
  }

  @override
  Future<MediaGrant> imagePreview(String source, String credential) async {
    final asset = _asset(source);
    if (asset == null) return preview(source, credential);
    final (target, headers, lifetime) = await _issueGrant(
      asset,
      purpose: 'PREVIEW',
    );
    final bounded = lifetime > const Duration(minutes: 2)
        ? const Duration(minutes: 2)
        : lifetime;
    return MediaGrant(target, headers, bounded);
  }

  @override
  Future<MediaGrant> preview(String source, String credential) async {
    final asset = _asset(source);
    if (asset == null) {
      return MediaGrant(
        _uri(source),
        const {},
        Duration.zero,
        protected: false,
      );
    }
    final (target, headers, lifetime) = await _issueGrant(
      asset,
      purpose: 'PREVIEW',
    );
    return MediaGrant(target, headers, lifetime);
  }

  @override
  Future<DownloadGrant> grant(
    DownloadRequest resource,
    String credential,
  ) async {
    final ebookMatch = RegExp(
      r'^eypa-ebook:([0-9]+):(EPUB|TXT)$',
    ).firstMatch(resource.source);
    if (ebookMatch != null) {
      final articleId = identifier(ebookMatch[1]);
      final format = ebookMatch[2]!;
      final owner = client.session.generation, revision = _revision;
      final ready = await client.session.readyCredential();
      _check(owner, revision);
      final target = client.api.baseUri.resolve(
        '/api/v1/content/articles/$articleId/export?format=$format',
      );
      final headers = <String, String>{
        ...client.headers(ready, method: 'GET'),
        ..._browserMediaHeaders(target, includeCookie: _cookie != null),
      };
      return DownloadGrant(target, headers);
    }
    final asset = resource.attachmentId == null
        ? _asset(resource.source)
        : identifier(resource.attachmentId);
    if (asset == null) throw const ApiException('此文件暂不支持在应用内下载，请前往网页端下载');
    final (target, headers, _) = await _issueGrant(
      asset,
      purpose: 'DOWNLOAD',
      articleId: resource.articleId,
    );
    return DownloadGrant(target, headers);
  }

  @override
  Future<void> warmUp() => _session().catchError((Object _) {});

  @override
  void clear() {
    _revision++;
    _cookie = null;
    _preparing = null;
  }

  @override
  void dispose() {
    clear();
    _transport?.close();
  }
}
