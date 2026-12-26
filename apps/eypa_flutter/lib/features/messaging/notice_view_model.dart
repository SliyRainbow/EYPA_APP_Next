import '../../core/auth/session_view_model.dart';
import '../../domain/models/message_summary.dart';

class NoticeViewModel extends SessionViewModel {
  NoticeViewModel(this.message, super.session);
  MessageSummary? message;
  @override
  void onIdentityChanged() {
    message = null;
  }
}
