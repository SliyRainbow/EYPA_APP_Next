import '../../domain/models/user_center.dart';

/// Host system image selection port for profile avatars and banners.
abstract interface class ImagePickerService {
  /// Opens the platform photo picker without broad storage permissions,
  /// crops and downscales to the target slot ratio, and returns JPEG bytes
  /// (`null` when the user cancels selection).
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot);
}

class UnsupportedImagePickerService implements ImagePickerService {
  const UnsupportedImagePickerService();

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;
}
