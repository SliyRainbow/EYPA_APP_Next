import 'dart:convert';
import '../../core/network/api_client.dart';

String stompFrame(
  String command,
  Map<String, String> headers, [
  String body = '',
]) {
  String escape(String value) => command == 'CONNECT'
      ? value
      : value
            .replaceAll('\\', r'\\')
            .replaceAll('\r', r'\r')
            .replaceAll('\n', r'\n')
            .replaceAll(':', r'\c');
  return '$command\n${headers.entries.map((e) => '${escape(e.key)}:${escape(e.value)}').join('\n')}\ncontent-length:${utf8.encode(body).length}\n\n$body\x00';
}

class StompFrame {
  StompFrame(this.command, this.headers, this.body);
  final String command, body;
  final Map<String, String> headers;
}

/// Bounded, byte-based parsing handles fragmented frames, UTF-8 and heartbeats.
class StompParser {
  final _buffer = <int>[];
  Iterable<StompFrame> add(List<int> bytes) sync* {
    if (_buffer.length + bytes.length > 256 * 1024) {
      throw const ApiException('私信响应过大');
    }
    _buffer.addAll(bytes);
    while (_buffer.isNotEmpty) {
      var start = 0;
      while (start < _buffer.length &&
          (_buffer[start] == 10 || _buffer[start] == 13)) {
        start++;
      }
      if (start > 0) _buffer.removeRange(0, start);
      if (_buffer.isEmpty) return;
      var headerEnd = -1, bodyStart = -1;
      for (var i = 0; i + 1 < _buffer.length; i++) {
        if (_buffer[i] == 10 && _buffer[i + 1] == 10) {
          headerEnd = i;
          bodyStart = i + 2;
          break;
        }
        if (i + 3 < _buffer.length &&
            _buffer[i] == 13 &&
            _buffer[i + 1] == 10 &&
            _buffer[i + 2] == 13 &&
            _buffer[i + 3] == 10) {
          headerEnd = i;
          bodyStart = i + 4;
          break;
        }
      }
      if (headerEnd < 0) return;
      final lines = utf8
          .decode(_buffer.sublist(0, headerEnd))
          .replaceAll('\r\n', '\n')
          .split('\n');
      final headers = <String, String>{};
      String unescape(String value) => value.replaceAllMapped(
        RegExp(r'\\(.)'),
        (match) => switch (match[1]) {
          'n' => '\n',
          'r' => '\r',
          'c' => ':',
          r'\' => '\\',
          _ => throw const ApiException('私信协议响应无效'),
        },
      );
      for (final line in lines.skip(1)) {
        final colon = line.indexOf(':');
        if (colon <= 0) throw const ApiException('私信协议响应无效');
        headers.putIfAbsent(
          unescape(line.substring(0, colon)),
          () => unescape(line.substring(colon + 1)),
        );
      }
      int end;
      if (headers.containsKey('content-length')) {
        final length = int.tryParse(headers['content-length']!);
        if (length == null || length < 0 || length > 256 * 1024) {
          throw const ApiException('私信协议长度无效');
        }
        end = bodyStart + length;
        if (_buffer.length <= end) return;
        if (_buffer[end] != 0) throw const ApiException('私信协议长度无效');
      } else {
        end = _buffer.indexOf(0, bodyStart);
        if (end < 0) return;
      }
      final body = utf8.decode(_buffer.sublist(bodyStart, end));
      _buffer.removeRange(0, end + 1);
      yield StompFrame(lines.first, headers, body);
    }
  }
}
