/// The server explicitly rejected the purchase. A transport failure or an
/// incomplete receipt does not establish this outcome.
class PurchaseRejected implements Exception {
  const PurchaseRejected(this.message);
  final String message;
  @override
  String toString() => message;
}
