import '../../core/network/api_client.dart';
import 'message_socket.dart';

Future<MessageSocket> connect(Uri uri) async =>
    throw const ApiException('此平台暂不支持实时私信');
