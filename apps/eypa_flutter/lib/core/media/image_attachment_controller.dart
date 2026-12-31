import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../../domain/models/user_center.dart';
import '../../platform/images/image_picker_service.dart';
import '../utils/error_formatter.dart';

enum ImageAttachmentStatus { uploading, uploaded, failed }

class ImageAttachmentItem {
  const ImageAttachmentItem({
    required this.id,
    required this.status,
    this.url,
    this.source,
    this.error,
  });

  final String id;
  final ImageAttachmentStatus status;
  final String? url;
  final UploadableImage? source;
  final String? error;
}

/// Manages a bounded list of image attachments across uploading, uploaded,
/// and failed states with retry, removal, and stale-callback guards.
class ImageAttachmentListController extends ChangeNotifier {
  ImageAttachmentListController({
    this.maxCount = 6,
    this.idPrefix = 'img-',
    List<String> initialUrls = const [],
    this.picker,
    this.onUpload,
    this.canMutate,
    this.isValid,
    this.onError,
  }) {
    for (var i = 0; i < initialUrls.length; i++) {
      _items.add(
        ImageAttachmentItem(
          id: 'existing-$i',
          status: ImageAttachmentStatus.uploaded,
          url: initialUrls[i],
        ),
      );
    }
  }

  final int maxCount;
  final String idPrefix;
  final ImagePickerService? picker;
  final Future<String> Function(UploadableImage image)? onUpload;
  final bool Function()? canMutate;
  final bool Function()? isValid;
  final void Function(String? error)? onError;

  final List<ImageAttachmentItem> _items = [];
  late final List<ImageAttachmentItem> _readOnlyItems = UnmodifiableListView(
    _items,
  );
  int _seq = 0;
  bool _disposed = false;

  List<ImageAttachmentItem> get items => _readOnlyItems;

  bool get hasUploading =>
      _items.any((item) => item.status == ImageAttachmentStatus.uploading);

  bool get hasFailed =>
      _items.any((item) => item.status == ImageAttachmentStatus.failed);

  List<String> get uploadedUrls => [
    for (final item in _items)
      if (item.status == ImageAttachmentStatus.uploaded && item.url != null)
        item.url!,
  ];

  String? get firstError => _items
      .where(
        (item) =>
            item.status == ImageAttachmentStatus.failed && item.error != null,
      )
      .map((item) => item.error!)
      .firstOrNull;

  bool get _canMutate => !_disposed && (canMutate?.call() ?? true);

  bool get _isValid => !_disposed && (isValid?.call() ?? true);

  Future<void> pickAndUpload() async {
    final imagePicker = picker;
    final upload = onUpload;
    if (!_canMutate || !_isValid || imagePicker == null || upload == null) {
      return;
    }
    if (_items.length >= maxCount) return;
    try {
      final picked = await imagePicker.pickGalleryImage();
      if (!_isValid || picked == null) return;
      if (_items.length >= maxCount) return;
      final id = '$idPrefix${++_seq}';
      onError?.call(null);
      _items.add(
        ImageAttachmentItem(
          id: id,
          status: ImageAttachmentStatus.uploading,
          source: picked,
        ),
      );
      notifyListeners();
      await _upload(id, picked, upload);
    } catch (exception) {
      if (_isValid) {
        onError?.call(formatUserError(exception, fallback: '无法读取所选图片，请重试'));
      }
    }
  }

  Future<void> retry(String id) async {
    final upload = onUpload;
    if (!_canMutate || !_isValid || upload == null) return;
    final index = _items.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final source = _items[index].source;
    if (source == null) return;
    onError?.call(null);
    _items[index] = ImageAttachmentItem(
      id: id,
      status: ImageAttachmentStatus.uploading,
      source: source,
    );
    notifyListeners();
    await _upload(id, source, upload);
  }

  Future<void> _upload(
    String id,
    UploadableImage image,
    Future<String> Function(UploadableImage image) upload,
  ) async {
    try {
      final url = await upload(image);
      if (!_isValid) return;
      final index = _items.indexWhere((item) => item.id == id);
      if (index < 0) return;
      _items[index] = ImageAttachmentItem(
        id: id,
        status: ImageAttachmentStatus.uploaded,
        url: url,
        source: image,
      );
      notifyListeners();
    } catch (exception) {
      if (!_isValid) return;
      final index = _items.indexWhere((item) => item.id == id);
      if (index < 0) return;
      _items[index] = ImageAttachmentItem(
        id: id,
        status: ImageAttachmentStatus.failed,
        source: image,
        error: formatUserError(exception, fallback: '图片上传失败，请重试'),
      );
      notifyListeners();
    }
  }

  void remove(String id) {
    if (!_canMutate) return;
    final before = _items.length;
    _items.removeWhere((item) => item.id == id);
    if (_items.length != before) {
      notifyListeners();
    }
  }

  void clear() {
    if (_disposed || _items.isEmpty) return;
    _items.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
