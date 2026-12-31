import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/match.dart';
import 'package:bilifox/models_new/match/match_info/contest.dart';
import 'package:bilifox/pages/common/common_controller.dart';
import 'package:bilifox/pages/common/dyn/common_dyn_controller.dart';
import 'package:get/get.dart';

class MatchInfoController extends CommonDynController with CommonReloadMixin {
  @override
  final int oid = int.parse(Get.parameters['cid']!);
  @override
  final int replyType = 27;

  final Rx<LoadingState<MatchContest?>> infoState =
      LoadingState<MatchContest?>.loading().obs;

  @override
  void onInit() {
    super.onInit();
    getMatchInfo();
  }

  Future<void> getMatchInfo() async {
    final res = await MatchHttp.matchInfo(oid);
    if (res.isSuccess) {
      queryData();
    }
    infoState.value = res;
  }
}
