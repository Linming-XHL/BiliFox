import 'dart:convert';

import 'package:bilifox/grpc/bilibili/rpc.pb.dart';
import 'package:bilifox/grpc/grpc_req.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/any.pb.dart';

void main() {
  test('percent-encoded grpc-message is retained without details-bin', () {
    final result = GrpcReq.errorFromHeaders(
      Headers.fromMap({
        'grpc-status': ['2'],
        'grpc-message': [Uri.encodeComponent('登录失效')],
        'bili-status-code': ['-101'],
      }),
    );
    expect(result.errMsg, '登录失效');
    expect(result.code, -101);
  });

  test('Bilibili protobuf details keep the original business error', () {
    final status = Status(
      code: 2,
      message: 'UNKNOWN',
      details: [
        Any(
          typeUrl: 'type.googleapis.com/bilibili.rpc.Status',
          value: Status(code: -400, message: '请求错误').writeToBuffer(),
        ),
      ],
    );
    final result = GrpcReq.errorFromHeaders(
      Headers.fromMap({
        'grpc-status': ['2'],
        'grpc-status-details-bin': [
          base64Encode(status.writeToBuffer()).replaceAll('=', ''),
        ],
      }),
    );
    expect(result.code, -400);
    expect(result.errMsg, '请求错误');
  });

  test('malformed binary details fall back to grpc-message', () {
    final result = GrpcReq.errorFromHeaders(
      Headers.fromMap({
        'grpc-status': ['2'],
        'grpc-status-details-bin': ['!!'],
        'grpc-message': ['Service%20Unavailable'],
      }),
    );
    expect(result.errMsg, 'Service Unavailable');
  });

  test('malformed percent encoding still preserves the error text', () {
    final result = GrpcReq.errorFromHeaders(
      Headers.fromMap({
        'grpc-status': ['2'],
        'grpc-message': ['Bad%'],
      }),
    );
    expect(result.errMsg, 'Bad%');
  });

  test('missing grpc status is explicit, never presumed success', () {
    expect(GrpcReq.errorFromHeaders(Headers()).errMsg, contains('缺少状态码'));
    expect(
      GrpcReq.errorFromHeaders(
        Headers.fromMap({
          'grpc-status': ['0', '14'],
        }),
      ).errMsg,
      contains('14'),
    );
  });
}
