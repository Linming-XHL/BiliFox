import 'package:bilifox/grpc/bilibili/app/playurl/v1.pb.dart';
import 'package:bilifox/grpc/grpc_req.dart';
import 'package:bilifox/grpc/url.dart';
import 'package:bilifox/http/loading_state.dart';
import 'package:fixnum/fixnum.dart';

abstract final class VideoGrpc {
  /// Requests the single-file stream used by Bilibili's default screen-cast
  /// protocol. fnval is deliberately zero so the response prefers durl
  /// instead of separate DASH audio/video tracks, which a generic DLNA
  /// renderer cannot consume as one media URL.
  static Future<LoadingState<ProjectReply>> project({
    required int aid,
    required int cid,
    required int qn,
  }) {
    return GrpcReq.request(
      GrpcUrl.project,
      ProjectReq(
        aid: Int64(aid),
        cid: Int64(cid),
        qn: Int64(qn),
        fnver: 0,
        fnval: 0,
        download: 0,
        forceHost: 2,
        fourk: true,
        protocol: 0,
        deviceType: 1,
      ),
      ProjectReply.fromBuffer,
    );
  }
}
