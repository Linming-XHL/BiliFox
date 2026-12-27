import 'dart:async';

import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:bilifox/grpc/reply_translation.dart';
import 'package:bilifox/http/loading_state.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';

final _id = Int64(324360945393);

ReplyInfo _reply([Int64? id]) => ReplyInfo(
  id: id ?? _id,
  oid: Int64(117855748098740),
  type: Int64.ONE,
  content: Content(message: 'original'),
  replyControl: ReplyControl(
    translationSwitch: TranslationSwitch.TRANSLATION_SWITCH_SHOW_TRANSLATION,
  ),
);

TranslateReplyResp _response(Int64 id, String message) => TranslateReplyResp(
  translatedReplies: [
    MapEntry(
      id,
      ReplyInfo(
        id: id,
        content: Content(message: 'original'),
        translatedContent: Content(message: message),
      ),
    ),
  ],
);

void main() {
  test(
    'successful translation is displayed, and toggling restores original',
    () async {
      final reply = _reply();
      var calls = 0;
      Future<LoadingState<TranslateReplyResp>> fetch() async {
        calls++;
        // Use the actual generated schema and serialized gRPC payload shape.
        final result = TranslateReplyResp.fromBuffer(
          _response(_id, '翻译内容').writeToBuffer(),
        );
        return Success(result);
      }

      expect(ReplyTranslation.displayedContent(reply).message, 'original');
      expect(await ReplyTranslation.toggle(reply, fetch), const Success(true));
      expect(ReplyTranslation.displayedContent(reply).message, '翻译内容');
      expect(reply.content.message, 'original');
      expect(await ReplyTranslation.toggle(reply, fetch), const Success(false));
      expect(ReplyTranslation.displayedContent(reply).message, 'original');
      expect(await ReplyTranslation.toggle(reply, fetch), const Success(true));
      expect(ReplyTranslation.displayedContent(reply).message, '翻译内容');
      expect(calls, 1);
    },
  );

  test(
    'nested reply uses its own translated content, not the parent',
    () async {
      final parent = _reply();
      final child = _reply(Int64(327000000001));
      parent.replies.add(child);
      await ReplyTranslation.toggle(
        child,
        () async => Success(_response(child.id, '子评论翻译')),
      );
      expect(ReplyTranslation.displayedContent(parent).message, 'original');
      expect(ReplyTranslation.displayedContent(child).message, '子评论翻译');
    },
  );

  test('missing rpid and empty translation keep original visible', () async {
    final reply = _reply();
    final wrongId = await ReplyTranslation.toggle(
      reply,
      () async => Success(_response(Int64.ONE, '错误目标')),
    );
    expect(wrongId, isA<Error>());
    final empty = await ReplyTranslation.toggle(
      reply,
      () async => Success(_response(_id, ' \n ')),
    );
    expect(empty, isA<Error>());
    expect(ReplyTranslation.isShowingTranslation(reply), false);
    expect(ReplyTranslation.displayedContent(reply).message, 'original');
  });

  test('duplicate tap is blocked while same reply is in flight', () async {
    final reply = _reply();
    final completer = Completer<LoadingState<TranslateReplyResp>>();
    var calls = 0;
    Future<LoadingState<TranslateReplyResp>> fetch() {
      calls++;
      return completer.future;
    }

    final first = ReplyTranslation.toggle(reply, fetch);
    expect(ReplyTranslation.isPending(reply), true);
    expect(await ReplyTranslation.toggle(reply, fetch), isA<Loading>());
    expect(calls, 1);
    completer.complete(Success(_response(_id, '完成')));
    expect(await first, const Success(true));
    expect(ReplyTranslation.isPending(reply), false);
  });

  test('exceptions and missing error descriptions allow retry', () async {
    final reply = _reply();
    final thrown = await ReplyTranslation.toggle(
      reply,
      () async => throw StateError('network failed'),
    );
    expect(thrown, isA<Error>());
    expect(ReplyTranslation.isPending(reply), false);
    final nullError = await ReplyTranslation.toggle(
      reply,
      () async => const Error(null, code: -101),
    );
    expect(nullError, isA<Error>());
    expect((nullError as Error).errMsg, isNotEmpty);
    expect(nullError.code, -101);
    expect(ReplyTranslation.displayedContent(reply).message, 'original');
    expect(
      await ReplyTranslation.toggle(
        reply,
        () async => Success(_response(_id, '重试成功')),
      ),
      const Success(true),
    );
    expect(ReplyTranslation.isPending(reply), false);
  });

  test('stale translation flag without content never hides original', () {
    final reply = _reply()..replyControl.showTranslation = true;
    expect(ReplyTranslation.isShowingTranslation(reply), false);
    expect(ReplyTranslation.displayedContent(reply).message, 'original');
  });
}
