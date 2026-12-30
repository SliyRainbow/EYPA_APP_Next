import 'package:flutter/services.dart';
import '../../core/network/api_client.dart';
import '../../domain/models/user_center.dart';
import 'image_picker_service.dart';

/// Bridges `cn.eqmemory.eypa/images` to Android `ACTION_GET_CONTENT`,
/// HarmonyOS `PhotoViewPicker`, and iOS `PHPickerViewController` with native
/// center-crop for profile images and full-frame preservation for evidence.
class PlatformImagePickerService implements ImagePickerService {
  const PlatformImagePickerService();

  static const _channel = MethodChannel('cn.eqmemory.eypa/images');

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) =>
      _pickSlot(slot.name);

  @override
  Future<UploadableImage?> pickEvidenceImage() => _pickSlot('evidence');

  @override
  Future<UploadableImage?> pickGalleryImage() =>
      _pickSlot('evidence', fileName: 'gallery.jpg');

  Future<UploadableImage?> _pickSlot(String slot, {String? fileName}) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('pickImage', {
        'slot': slot,
      });
      if (bytes == null || bytes.isEmpty) return null;
      return UploadableImage(
        bytes: bytes,
        fileName: fileName ?? '$slot.jpg',
        mimeType: 'image/jpeg',
      );
    } on MissingPluginException {
      throw const ApiException('当前平台暂不支持选图上传');
    } on PlatformException catch (error) {
      throw ApiException(error.message ?? '无法读取所选图片');
    }
  }
}
