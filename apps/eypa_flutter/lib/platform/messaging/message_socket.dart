abstract interface class MessageSocket {
  Stream<List<int>> get messages;
  void send(String frame);
  Future<void> close();
}

typedef MessageSocketFactory = Future<MessageSocket> Function(Uri uri);
