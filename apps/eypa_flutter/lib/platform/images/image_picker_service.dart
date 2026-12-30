import '../../domain/models/user_center.dart';

/// Host system image selection port for profile avatars, banners, and
/// uncropped after-sales evidence photos.
abstract interface class ImagePickerService {
  /// Opens the platform photo picker without broad storage permissions,
  /// crops and downscales to the target slot ratio, and returns JPEG bytes
  /// (`null` when the user cancels selection).
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot);

  /// Opens the platform photo picker without cropping so packaging labels and
  /// item defects remain intact, downscaling only overly large edges, and
  /// returns JPEG bytes (`null` when the user cancels selection).
  Future<UploadableImage?> pickEvidenceImage();

  /// Opens the platform photo picker without cropping for community posts and
  /// comments, downscaling only overly large edges, and returns image bytes
  /// (`null` when the user cancels selection).
  Future<UploadableImage?> pickGalleryImage();
}

class UnsupportedImagePickerService implements ImagePickerService {
  const UnsupportedImagePickerService();

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;

  @override
  Future<UploadableImage?> pickEvidenceImage() async => null;

  @override
  Future<UploadableImage?> pickGalleryImage() async => null;
}
