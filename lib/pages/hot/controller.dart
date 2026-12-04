import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/http/video.dart';
import 'package:bilifox/models/model_hot_video_item.dart';
import 'package:bilifox/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:bilifox/pages/common/common_list_controller.dart';

class HotController
    extends CommonListController<List<HotVideoItemModel>, HotVideoItemModel>
    with RefreshImplMixin {
  @override
  void onInit() {
    super.onInit();
    queryData();
  }

  @override
  Future<LoadingState<List<HotVideoItemModel>>> customGetData() =>
      VideoHttp.hotVideoList(
        pn: page,
        ps: 20,
      );
}
