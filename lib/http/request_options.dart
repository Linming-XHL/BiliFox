/// Requests carrying access or refresh credentials must not be logged, retried,
/// redirected, or surfaced in URL-bearing error toasts.
const sensitiveRequestExtraKey = 'sensitiveRequest';
