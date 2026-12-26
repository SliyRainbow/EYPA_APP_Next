import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../../core/auth/session.dart';
import '../../core/network/api_client.dart';
import '../../domain/models/purchase_rejected.dart';
import 'next_credentials.dart';
import 'next_response.dart';
import 'next_error.dart';

class NextClient {
  NextClient(this.api, this.session);
  final ApiClient api;
  final Session session;

  // Only for purchase routes supporting server replay. Retain no payload
  // or credentials. A retry is always an explicit user action.
  int? _purchaseOwner;
  final _unresolved = <String, String>{};
  final _submitting = <String>{};

  Future<T> purchase<T>(
    String path,
    JsonMap body,
    T Function(dynamic) decode,
  ) async {
    if (!session.isLoggedIn) throw const PurchaseRejected('请先登录');
    final owner = session.generation;
    if (owner != _purchaseOwner) {
      _purchaseOwner = owner;
      _unresolved.clear();
      _submitting.clear();
    }
    final fingerprint = sha256
        .convert(utf8.encode(jsonEncode([path, body])))
        .toString();
    if (!_unresolved.containsKey(fingerprint) && _unresolved.length >= 32) {
      throw const ApiException('有多笔购买结果尚未确认，请先核对订单');
    }
    final key = _unresolved.putIfAbsent(fingerprint, nextUuidV4);
    if (!_submitting.add(key)) throw const ApiException('正在提交，请稍候');
    try {
      final data = await request(
        'POST',
        path,
        requireLogin: true,
        extraHeaders: {'Idempotency-Key': key},
        body: body,
      );
      if (session.generation != owner) throw const ApiException('登录状态已改变');
      final result = decode(data);
      _unresolved.remove(fingerprint);
      return result;
    } on ApiException catch (error) {
      // A timeout, transport error, 5xx or invalid receipt can follow a commit.
      // Only a verified rejection may end an unresolved attempt. A
      // malformed 2xx envelope can also be decoded as a generic API error.
      if (error.errorCode != null &&
          !error.errorCode!.endsWith('idempotency_conflict') &&
          const {400, 403, 404, 409, 422}.contains(error.statusCode)) {
        if (_purchaseOwner == owner) _unresolved.remove(fingerprint);
        throw PurchaseRejected(error.message);
      }
      rethrow;
    } finally {
      _submitting.remove(key);
    }
  }

  Future<dynamic> request(
    String method,
    String path, {
    Map<String, String>? query,
    JsonMap? body,
    Uint8List? rawBytes,
    String? contentType,
    Map<String, String> extraHeaders = const {},
    bool requireLogin = false,
  }) async {
    final owner = session.generation;
    var credential = await session.readyCredential();
    if (owner != session.generation) throw const ApiException('登录状态已改变');
    if (requireLogin && credential.isEmpty) {
      throw const ApiException('请先登录', statusCode: 401);
    }
    ApiResponse response;
    try {
      response = await api.exchange(
        method,
        path,
        query: query,
        body: body,
        rawBytes: rawBytes,
        contentType: contentType,
        headers: {
          ...headers(credential, method: method),
          ...extraHeaders,
        },
        decodeError: nextApiError,
      );
    } on ApiException catch (error) {
      if (method == 'GET' &&
          credential.isNotEmpty &&
          error.statusCode == 401 &&
          error.errorCode == 'auth.access_expired' &&
          owner == session.generation) {
        credential = await session.readyCredential(force: true);
        if (owner != session.generation) throw const ApiException('登录状态已改变');
        response = await api.exchange(
          method,
          path,
          query: query,
          body: body,
          rawBytes: rawBytes,
          contentType: contentType,
          headers: {
            ...headers(credential, method: method),
            ...extraHeaders,
          },
          decodeError: nextApiError,
        );
      } else {
        rethrow;
      }
    }
    if (owner != session.generation) throw const ApiException('登录状态已改变');
    return nextData(response.data);
  }

  Map<String, String> headers(String credential, {String method = 'GET'}) => {
    if (credential.isNotEmpty)
      'Authorization': NextCredentials.decode(credential).authorization
    else if (method != 'GET' && method != 'HEAD')
      'X-EUFrame-CSRF': '1',
  };
}
