import 'package:flutter/services.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/downloads/download_service.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/download_request.dart';

class DownloadViewModel extends SessionViewModel {
  DownloadViewModel(this.service, this.resource) : super(service.session);
  final DownloadService service;
  final DownloadRequest resource;
  bool busy = false, completed = false, identityInvalid = false;
  bool _ownsTransfer = false;
  String? error;
  int received = 0;
  int? total;
  Future<void> save() async {
    if (busy || completed || disposed || identityInvalid) return;
    if (service.busy) {
      error = '另一个下载正在进行';
      notifyListeners();
      return;
    }
    _ownsTransfer = true;
    busy = true;
    error = null;
    received = 0;
    total = null;
    notifyListeners();
    try {
      final result = await service.save(resource, (bytes, size) {
        if (disposed || identityInvalid) return;
        received = bytes;
        total = size;
        notifyListeners();
      });
      if (!disposed && !identityInvalid) completed = result;
    } on MissingPluginException {
      if (!disposed) error = '当前平台尚未支持文件保存';
    } on PlatformException {
      if (!disposed) error = '无法写入所选位置，请检查存储空间和权限';
    } catch (exception) {
      if (!disposed) {
        error = formatUserError(exception, fallback: '下载失败，请稍后重试');
      }
    } finally {
      _ownsTransfer = false;
      if (!disposed) {
        busy = false;
        notifyListeners();
      }
    }
  }

  void cancel() {
    if (_ownsTransfer) service.cancel();
  }

  @override
  void dispose() {
    cancel();
    super.dispose();
  }

  @override
  void onIdentityChanged() {
    identityInvalid = true;
    cancel();
  }
}
