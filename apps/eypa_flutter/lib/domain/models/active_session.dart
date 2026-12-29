enum SessionChannel {
  web('网页端'),
  native('移动客户端'),
  unknown('未知设备');

  const SessionChannel(this.label);

  final String label;
}

class ActiveSession {
  const ActiveSession({
    required this.id,
    required this.familyId,
    required this.channel,
    required this.issuedAt,
    required this.expiresAt,
    required this.current,
  });

  final String id;
  final String familyId;
  final SessionChannel channel;
  final String issuedAt;
  final String expiresAt;
  final bool current;
}
