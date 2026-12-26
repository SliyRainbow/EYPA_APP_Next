import 'package:http/http.dart' as http;

Future<http.StreamedResponse> sendHttpRequest(
  http.Client client,
  http.BaseRequest request,
) => client.send(request);
