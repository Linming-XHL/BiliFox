import 'package:bilifox/grpc/bilibili/main/community/reply/v1.pb.dart';
import 'package:bilifox/http/loading_state.dart';

/// Keeps the original comment intact; translation is a separate display state.
/// In-flight state is per ReplyInfo instance, so rebuilding a comment does not
/// allow a second request, and leaving a list does not retain its comments.
abstract final class ReplyTranslation {
  static final _pending = Expando<bool>();

  static bool isPending(ReplyInfo reply) => _pending[reply] == true;

  static bool _hasTranslation(ReplyInfo reply) =>
      reply.hasTranslatedContent() &&
      reply.translatedContent.message.trim().isNotEmpty;

  static bool isShowingTranslation(ReplyInfo reply) =>
      reply.replyControl.showTranslation && _hasTranslation(reply);

  static Content displayedContent(ReplyInfo reply) =>
      isShowingTranslation(reply) ? reply.translatedContent : reply.content;

  /// Returns the new visible state, an actionable error, or Loading if this
  /// exact comment is already awaiting a translation.
  static Future<LoadingState<bool>> toggle(
    ReplyInfo reply,
    Future<LoadingState<TranslateReplyResp>> Function() fetch,
  ) async {
    if (isPending(reply)) return LoadingState.loading();
    if (isShowingTranslation(reply)) {
      reply.ensureReplyControl().showTranslation = false;
      return const Success(false);
    }
    if (_hasTranslation(reply)) {
      reply.ensureReplyControl().showTranslation = true;
      return const Success(true);
    }

    _pending[reply] = true;
    try {
      final res = await fetch();
      switch (res) {
        case Success(:final response):
          // TranslateReplyResp is keyed by rpid; never substitute another
          // reply or display an empty translation as if it were successful.
          final translated = response.translatedReplies[reply.id];
          if (translated == null || !_hasTranslation(translated)) {
            return const Error('翻译结果为空');
          }
          reply.translatedContent = translated.translatedContent;
          reply.ensureReplyControl().showTranslation = true;
          return const Success(true);
        case Error(:final errMsg, :final code):
          return Error(
            (errMsg == null || errMsg.trim().isEmpty)
                ? '翻译接口未返回错误信息，请稍后重试'
                : errMsg,
            code: code,
          );
        case Loading():
          return const Error('翻译未完成，请稍后重试');
      }
    } catch (_) {
      // Do not expose request headers or account credentials in a toast.
      return const Error('翻译请求异常，请稍后重试');
    } finally {
      _pending[reply] = null;
    }
  }
}
