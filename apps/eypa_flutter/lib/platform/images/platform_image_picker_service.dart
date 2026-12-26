import 'package:flutter/services.dart';
import '../../core/network/api_client.dart';
import '../../domain/models/user_center.dart';
import 'image_picker_service.dart';

/// Bridges `cn.eqmemory.eypa/images` to Android `ACTION_GET_CONTENT` and
/// HarmonyOS `PhotoViewPicker` with native center-crop and JPEG compression.
class PlatformImagePickerService implements ImagePickerService {
  const PlatformImagePickerService();

  static const _channel = MethodChannel('cn.eqmemory.eypa/images');

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('pickImage', {
        'slot': slot.name,
      });
      if (bytes == null || bytes.isEmpty) return null;
      return UploadableImage(
        bytes: bytes,
        fileName: '${slot.name}.jpg',
        mimeType: 'image/jpeg',
      );
    } on MissingPluginException {
      throw const ApiException('当前平台暂不支持选图上传');
    } on PlatformException catch (error) {
      throw ApiException(error.message ?? '无法读取所选图片');
    }
  }
}
