import 'dart:typed_data';
import '../../domain/models/user_center.dart';
import '../../platform/images/image_picker_service.dart';

/// Demo-mode image picker that returns a small valid PNG sample so users can
/// exercise private evidence upload, preview, and removal in `EYPA_DEMO=true`.
class DemoImagePickerService implements ImagePickerService {
  const DemoImagePickerService();

  // Minimal valid 1x1 lavender PNG (68 bytes).
  static final Uint8List _samplePng = Uint8List.fromList(const [
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x02,
    0x00,
    0x00,
    0x00,
    0x90,
    0x77,
    0x53,
    0xDE,
    0x00,
    0x00,
    0x00,
    0x0C,
    0x49,
    0x44,
    0x41,
    0x54,
    0x08,
    0xD7,
    0x63,
    0xB8,
    0x9B,
    0xEE,
    0x1F,
    0x00,
    0x03,
    0x5F,
    0x01,
    0xA8,
    0x7C,
    0x1E,
    0x4D,
    0x1B,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;

  @override
  Future<UploadableImage?> pickEvidenceImage() async => UploadableImage(
    bytes: _samplePng,
    fileName: 'demo-evidence.png',
    mimeType: 'image/png',
  );

  @override
  Future<UploadableImage?> pickGalleryImage() async => UploadableImage(
    bytes: _samplePng,
    fileName: 'demo-gallery.png',
    mimeType: 'image/png',
  );
}
