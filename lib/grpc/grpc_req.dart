import 'dart:convert';
import 'dart:typed_data';

import 'package:bilifox/grpc/bilibili/rpc.pb.dart';
import 'package:bilifox/http/constants.dart';
import 'package:bilifox/http/init.dart';
import 'package:bilifox/http/loading_state.dart';
import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:protobuf/protobuf.dart' show GeneratedMessage;

abstract final class GrpcReq {
  static const _isolateSize = 256 * 1024;
  static const _gzipMinLength = 64;

  static final options = Options(
    contentType: 'application/grpc',
    responseType: ResponseType.bytes,
  );

  static Uint8List compressProtobuf(Uint8List proto) {
    final compress = proto.length > _gzipMinLength;
    if (compress) {
      proto = const GZipEncoder().encodeBytes(proto);
    }
    return Uint8List(5 + proto.length)
      ..[0] = compress ? 1 : 0
      ..buffer.asByteData(1, 4).setInt32(0, proto.length, Endian.big)
      ..setAll(5, proto);
  }

  static Uint8List decompressProtobuf(Uint8List data) {
    final length = ByteData.sublistView(data, 1, 5).getInt32(0, Endian.big);

    if (data[0] == 1) {
      return Request.gzip.convert(Uint8List.sublistView(data, 5, length + 5))
          as Uint8List;
    } else {
      return Uint8List.sublistView(data, 5, length + 5);
    }
  }

  static LoadingState<T> _parse<T>((Uint8List, T Function(Uint8List)) args) {
    try {
      final data = decompressProtobuf(args.$1);
      final grpcResponse = args.$2(data);
      return Success(grpcResponse);
    } catch (e) {
      return Error(e.toString());
    }
  }

  static Future<LoadingState<T>> request<T extends GeneratedMessage>(
    String url,
    GeneratedMessage request,
    T Function(Uint8List) grpcParser, {
    bool isolate = false,
  }) async {
    final response = await Request().post<Uint8List>(
      HttpString.appBaseUrl + url,
      data: compressProtobuf(request.writeToBuffer()),
      options: options,
    );

    if (response.data case final Map map) {
      final message = map['message'];
      return Error(
        message is String && message.trim().isNotEmpty
            ? message
            : 'gRPC 请求失败（HTTP ${response.statusCode ?? '未知'}）',
      );
    }

    if (_lastHeader(response.headers, 'grpc-status') == '0') {
      final data = response.data;
      if (data is Uint8List) {
        return isolate && data.length > _isolateSize
            ? compute(_parse, (data, grpcParser))
            : _parse((data, grpcParser));
      } else {
        return Error('grpc: ${data.runtimeType} is not Uint8List');
      }
    }
    return errorFromHeaders(response.headers);
  }

  static String? _lastHeader(Headers headers, String name) =>
      headers[name]?.lastOrNull;

  /// Preserve server business errors, including responses where only
  /// grpc-message or grpc-status is present. An absent status is not success:
  /// native gRPC may put the final status in trailers unavailable to a client.
  static Error errorFromHeaders(Headers headers) {
    final status = _lastHeader(headers, 'grpc-status');
    final headerCode = int.tryParse(
      _lastHeader(headers, 'bili-status-code') ?? '',
    );
    int? code;
    String? message;
    final details = _lastHeader(headers, 'grpc-status-details-bin');
    if (details != null && details.isNotEmpty) {
      try {
        final rpcStatus = Status.fromBuffer(
          base64Decode(base64.normalize(details)),
        );
        final messages = <String>[];
        for (final any in rpcStatus.details) {
          if (any.typeUrl.isNotEmpty && !any.typeUrl.endsWith('.Status')) {
            continue;
          }
          try {
            final detail = Status.fromBuffer(any.value);
            if (detail.hasCode() && code == null) code = detail.code;
            if (detail.message.trim().isNotEmpty) {
              messages.add(detail.message);
            }
          } catch (_) {
            // Other Any detail types need not have Bilibili's Status shape.
          }
        }
        if (messages.isNotEmpty) {
          message = messages.join('\n');
        } else if (rpcStatus.message.trim().isNotEmpty) {
          message = rpcStatus.message;
        }
      } catch (_) {
        // Malformed binary metadata must not hide a readable grpc-message.
      }
    }
    final headerMessage = _lastHeader(headers, 'grpc-message');
    if (message == null &&
        headerMessage != null &&
        headerMessage.trim().isNotEmpty) {
      try {
        message = Uri.decodeComponent(headerMessage);
      } catch (_) {
        message = headerMessage;
      }
    }
    if (message == null || message.trim().isEmpty) {
      message = status == null || status.isEmpty
          ? 'gRPC 响应缺少状态码，请稍后重试'
          : 'gRPC 状态 $status，服务器未返回错误信息';
    }
    return Error(message, code: code ?? (headerCode != 0 ? headerCode : null));
  }

  // static Future playerOnline({
  //   int aid = 0,
  //   int cid = 0,
  // }) {
  //   return _request(
  //       GrpcUrl.playerOnline,
  //       PlayerOnlineReq(aid: Int64(aid), cid: Int64(cid), playOpen: true),
  //       PlayerOnlineReply.fromBuffer,
  //       onSuccess: (response) => response.totalNumberText);
  // }

  // static Future popular(int idx) {
  //   return _request(GrpcUrl.popular, PopularResultReq(idx: Int64(idx)),
  //       PopularReply.fromBuffer, onSuccess: (response) {
  //     response.items.retainWhere((item) => item.smallCoverV5.base.goto == 'av');
  //     return {'status': true, 'data': response.items};
  //   });
  // }
}
