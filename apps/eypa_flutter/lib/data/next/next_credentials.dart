import 'dart:convert';
import '../../core/network/api_client.dart';

class NextCredentials {
  const NextCredentials(this.access, this.refresh, this.expiresAt);
  final String access, refresh;
  final DateTime expiresAt;

  factory NextCredentials.decode(String value) {
    try {
      final data = jsonObject(jsonDecode(value));
      final access = data['access'], refresh = data['refresh'];
      final expires = DateTime.tryParse('${data['expiresAt']}');
      if (data['version'] != 2 ||
          access is! String ||
          refresh is! String ||
          !_validValue(access) ||
          !_validValue(refresh) ||
          expires == null) {
        throw const FormatException();
      }
      return NextCredentials(access, refresh, expires);
    } catch (_) {
      throw const ApiException('登录凭据无效，请重新登录', statusCode: 401);
    }
  }

  factory NextCredentials.fromOAuthToken(dynamic payload, {DateTime? now}) {
    final data = jsonObject(payload);
    final access = data['access_token'];
    final refresh = data['refresh_token'];
    final type = data['token_type'];
    final seconds = int.tryParse('${data['expires_in']}');
    if (access is! String ||
        refresh is! String ||
        type is! String ||
        type.toLowerCase() != 'bearer' ||
        !_validValue(access) ||
        !_validValue(refresh) ||
        seconds == null ||
        seconds <= 0 ||
        seconds > 86400) {
      throw const ApiException('NEXT 未返回有效的 OAuth 令牌', statusCode: 401);
    }
    return NextCredentials(
      access,
      refresh,
      (now ?? DateTime.now().toUtc()).add(Duration(seconds: seconds)),
    );
  }

  String get authorization => 'Bearer $access';

  String encode() => jsonEncode({
    'version': 2,
    'access': access,
    'refresh': refresh,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  });

  static bool _validValue(String value) =>
      value.isNotEmpty &&
      value.length <= 3000 &&
      !RegExp(r'[\x00-\x20\x7f;,]').hasMatch(value);
}

class NextCookie {
  const NextCookie(
    this.name,
    this.value,
    this.domain,
    this.path,
    this.httpOnly,
    this.lifetime, {
    this.hostOnly = true,
  });
  final String name, value, domain, path;
  final bool httpOnly;
  final bool hostOnly;
  final Duration lifetime;

  bool appliesTo(Uri uri) =>
      uri.scheme == 'https' &&
      (uri.host == domain || !hostOnly && uri.host.endsWith('.$domain')) &&
      (uri.path == path ||
          uri.path.startsWith(path.endsWith('/') ? path : '$path/'));

  static List<NextCookie> parse(String header, Uri origin) {
    final result = <NextCookie>[];
    for (final record in header.split(RegExp(r',(?=\s*[A-Za-z0-9_-]+=)'))) {
      final parts = record.split(';').map((part) => part.trim()).toList();
      final equals = parts.first.indexOf('=');
      if (equals <= 0) continue;
      final name = parts.first.substring(0, equals),
          value = parts.first.substring(equals + 1);
      if (!NextCredentials._validValue(value)) continue;
      final attributes = <String, String>{};
      for (final part in parts.skip(1)) {
        final separator = part.indexOf('=');
        attributes[(separator < 0 ? part : part.substring(0, separator))
            .toLowerCase()] = separator < 0
            ? ''
            : part.substring(separator + 1);
      }
      final domain = (attributes['domain'] ?? origin.host)
          .replaceFirst(RegExp(r'^\.'), '')
          .toLowerCase();
      final sharedMedia =
          name == 'euframe_media' &&
          (origin.host == 'next.eqmemory.cn' || origin.host == 'eqmemory.cn') &&
          domain == 'eqmemory.cn';
      final seconds = int.tryParse(attributes['max-age'] ?? '') ?? 0;
      if (!attributes.containsKey('secure') ||
          (domain != origin.host && !sharedMedia) ||
          seconds <= 0) {
        continue;
      }
      result.add(
        NextCookie(
          name,
          value,
          domain,
          attributes['path'] ?? '/',
          attributes.containsKey('httponly'),
          Duration(seconds: seconds),
          hostOnly: !attributes.containsKey('domain'),
        ),
      );
    }
    return result;
  }
}
