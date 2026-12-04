import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/user.dart';
import 'package:bilifox/models_new/follow/data.dart';
import 'package:bilifox/pages/follow_type/controller.dart';

class FollowSameController extends FollowTypeController {
  @override
  Future<LoadingState<FollowData>> customGetData() =>
      UserHttp.sameFollowing(mid: mid, pn: page);
}
