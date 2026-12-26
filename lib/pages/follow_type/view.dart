import 'package:bilifox/common/skeleton/msg_feed_top.dart';
import 'package:bilifox/common/sliver_single_child_delegate.dart';
import 'package:bilifox/common/widgets/flutter/refresh_indicator.dart';
import 'package:bilifox/common/widgets/loading_widget/http_error.dart';
import 'package:bilifox/common/widgets/scaffold/simple_scaffold.dart';
import 'package:bilifox/common/widgets/view_sliver_safe_area.dart';
import 'package:bilifox/http/loading_state.dart';
import 'package:bilifox/models_new/follow/list.dart';
import 'package:bilifox/pages/follow/widgets/follow_item.dart';
import 'package:bilifox/pages/follow_type/controller.dart';
import 'package:bilifox/utils/grid.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart'
    hide SliverGridDelegateWithMaxCrossAxisExtent;

abstract class FollowTypePageState<T extends StatefulWidget> extends State<T> {
  FollowTypeController get controller;

  PreferredSizeWidget? get appBar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return SimpleScaffold(
      appBar: appBar,
      body: refreshIndicator(
        onRefresh: controller.onRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          // controller: controller.scrollController,
          slivers: [
            ViewSliverSafeArea.all(
              sliver: Obx(
                () => _buildBody(theme, controller.loadingState.value),
              ),
            ),
          ],
        ),
      ),
    );
  }

  late final gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: Grid.smallCardWidth * 2,
    mainAxisExtent: 66,
  );

  Widget _buildBody(
    ColorScheme theme,
    LoadingState<List<FollowItemModel>?> loadingState,
  ) {
    return switch (loadingState) {
      Loading() => SliverGrid(
        gridDelegate: gridDelegate,
        delegate: const SliverSingleChildDelegate(
          count: 16,
          child: MsgFeedTopSkeleton(),
        ),
      ),
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGrid.builder(
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) {
                  if (index == response.length - 1) {
                    controller.onLoadMore();
                  }
                  return buildItem(index, response[index]);
                },
                itemCount: response.length,
              )
            : HttpError(onReload: controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    };
  }

  Widget buildItem(int index, FollowItemModel item) => FollowItem(item: item);
}
