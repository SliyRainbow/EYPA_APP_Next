import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/network/api_client.dart';

/// Flutter can reuse a decoded image before asking the byte cache to fetch.
class AuthorizedImageProvider extends ImageProvider<(MediaImageKey, int)> {
  const AuthorizedImageProvider(this.reference, this.decodeWidth);
  final MediaImageReference reference;
  final int decodeWidth;
  @override
  Future<(MediaImageKey, int)> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture((reference.identity, decodeWidth));
  @override
  ImageStreamCompleter loadImage(
    (MediaImageKey, int) key,
    ImageDecoderCallback decode,
  ) {
    final stream = MultiFrameImageStreamCompleter(
      codec: _decode(decode),
      scale: 1,
    );
    late final ImageStreamListener observer;
    observer = ImageStreamListener(
      (image, synchronous) {
        image.dispose();
        stream.removeListener(observer);
      },
      onError: (Object error, StackTrace? stack) {
        reference.invalidate();
        PaintingBinding.instance.imageCache.evict(key);
        stream.removeListener(observer);
      },
    );
    // Consume late cancellation even after the last UI listener left. Release
    // this observer at the first frame/error so animations are not kept alive.
    stream.addListener(observer);
    return stream;
  }

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    try {
      final bytes = await reference.loadBytes();
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (width, height) => ui.TargetImageSize(
          width: decodeWidth < width ? decodeWidth : width,
        ),
      );
    } catch (_) {
      // Transport exceptions may include signed URLs. Never surface them through
      // Flutter's image diagnostics, including after the image left the viewport.
      throw const ApiException('图片暂时无法加载');
    }
  }
}
