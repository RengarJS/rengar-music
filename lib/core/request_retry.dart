import 'dart:async';
import 'dart:io';

const maxRequestAttempts = 3;
const maxPlaybackAttempts = 5;
const playbackRetryDelay = Duration(seconds: 1);

bool isRequestFailure(Object error) =>
    error is HttpException ||
    error is SocketException ||
    error is HandshakeException ||
    error is TimeoutException;

Future<T> retryRequest<T>(
  Future<T> Function(int attempt) send, {
  bool Function()? cancelled,
}) async {
  for (var attempt = 1; ; attempt++) {
    try {
      return await send(attempt);
    } catch (error) {
      if (attempt >= maxRequestAttempts ||
          cancelled?.call() == true ||
          !isRequestFailure(error)) {
        rethrow;
      }
    }
  }
}
