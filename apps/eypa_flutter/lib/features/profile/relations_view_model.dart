import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';

class RelationsViewModel extends SessionViewModel {
  RelationsViewModel(
    ProfileRepository repository,
    int userId,
    this.relation,
    Session session,
  ) : users = PagedListViewModel(
        (page) => repository.relations(userId, page, relation),
        (user) => user.id,
      ),
      super(session);
  final UserRelation relation;
  final PagedListViewModel<UserProfile> users;
  @override
  void onIdentityChanged() {
    users.refresh(discard: true);
  }

  @override
  void dispose() {
    users.dispose();
    super.dispose();
  }
}
