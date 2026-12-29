import Darwin
import Flutter
import ImageIO
import PhotosUI
import UIKit

// The user selects a directory before Dart requests a single-use grant.
// Only the opaque transfer ID crosses the channel. All file work is serial.
final class NativePickers: NSObject, UIDocumentPickerDelegate, UIImagePickerControllerDelegate,
  UINavigationControllerDelegate {
  private weak var controller: FlutterViewController?
  private let files: FlutterMethodChannel
  private let images: FlutterMethodChannel
  private let io = DispatchQueue(label: "cn.eqmemory.eypa.picker.io", qos: .userInitiated)
  private var pending: FlutterResult?
  private var name = ""
  private var slot = "avatar"
  private var saving = false
  private var document: SelectedDocument?  // Access only on io.

  init(controller: FlutterViewController) {
    self.controller = controller
    files = FlutterMethodChannel(name: "cn.eqmemory.eypa/files", binaryMessenger: controller.binaryMessenger)
    images = FlutterMethodChannel(name: "cn.eqmemory.eypa/images", binaryMessenger: controller.binaryMessenger)
    super.init()
    files.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterMethodNotImplemented); return }
      self.handleFile(call, result: result)
    }
    images.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "pickImage" else { result(FlutterMethodNotImplemented); return }
      let args = call.arguments as? [String: Any]
      let rawSlot = args?["slot"] as? String ?? "avatar"
      let slot = (rawSlot == "banner" || rawSlot == "evidence") ? rawSlot : "avatar"
      self.pickImage(slot: slot, result: result)
    }
  }

  private func presenter(_ result: @escaping FlutterResult) -> UIViewController? {
    guard pending == nil, let controller, controller.presentedViewController == nil,
      controller.viewIfLoaded?.window != nil else {
      result(FlutterError(code: "picker_busy", message: "当前无法打开系统选择器", details: nil))
      return nil
    }
    pending = result
    return controller
  }

  private func complete(_ value: Any?) {
    let reply = pending
    pending = nil
    reply?(value)
  }

  private func handleFile(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    if call.method == "create" {
      guard !saving, let value = args?["name"] as? String,
        SelectedDocument.validName(value) else {
        result(Self.fileError()); return
      }
      guard let host = presenter(result) else { return }
      name = value
      let picker = UIDocumentPickerViewController(documentTypes: ["public.folder"], in: .open)
      picker.delegate = self
      picker.allowsMultipleSelection = false
      picker.modalPresentationStyle = .fullScreen
      host.present(picker, animated: true)
      return
    }
    guard ["write", "abort", "finish"].contains(call.method) else {
      result(FlutterMethodNotImplemented); return
    }
    let id = args?["id"] as? String
    let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data
    let method = call.method
    io.async {
      guard let current = self.document, current.id == id else {
        DispatchQueue.main.async { result(Self.fileError()) }
        return
      }
      do {
        if method == "write" {
          guard let data = bytes else { throw PickerFailure.invalid }
          try current.write(data)
        } else {
          if method == "finish" { try current.finish() } else { current.abort() }
          self.document = nil
        }
        DispatchQueue.main.async {
          if method != "write" { self.saving = false }
          result(nil)
        }
      } catch {
        current.abort()
        self.document = nil
        DispatchQueue.main.async {
          self.saving = false
          result(Self.fileError())
        }
      }
    }
  }

  private static func fileError() -> FlutterError {
    FlutterError(code: "file_store", message: "无法写入所选位置", details: nil)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    complete(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let folder = urls.first else { complete(nil); return }
    let fileName = name
    io.async {
      do {
        let file = try SelectedDocument(folder: folder, name: fileName)
        self.document = file
        DispatchQueue.main.async {
          self.saving = true
          self.complete(file.id)
        }
      } catch {
        DispatchQueue.main.async { self.complete(Self.fileError()) }
      }
    }
  }

  private func pickImage(slot: String, result: @escaping FlutterResult) {
    guard let host = presenter(result) else { return }
    self.slot = slot
    if #available(iOS 14, *) {
      var config = PHPickerConfiguration()
      config.filter = .images
      config.selectionLimit = 1
      let picker = PHPickerViewController(configuration: config)
      picker.delegate = self
      picker.modalPresentationStyle = .fullScreen
      host.present(picker, animated: true)
    } else {
      guard UIImagePickerController.isSourceTypeAvailable(.photoLibrary) else {
        complete(Self.imageError()); return
      }
      let picker = UIImagePickerController()
      picker.sourceType = .photoLibrary
      picker.delegate = self
      picker.modalPresentationStyle = .fullScreen
      host.present(picker, animated: true)
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true) { self.complete(nil) }
  }

  func imagePickerController(_ picker: UIImagePickerController,
    didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
    let url = info[.imageURL] as? URL
    let selectedSlot = slot
    // Keep the legacy picker's temporary representation alive until read.
    io.async {
      let output = autoreleasepool { Self.thumbnail(url, slot: selectedSlot) }
      DispatchQueue.main.async {
        picker.dismiss(animated: true) { self.completeImage(output) }
      }
    }
  }

  private static func imageError() -> FlutterError {
    FlutterError(code: "image_picker", message: "无法处理所选图片，请换一张重试", details: nil)
  }

  private func encode(_ url: URL?, slot: String) {
    let output = autoreleasepool { Self.thumbnail(url, slot: slot) }
    DispatchQueue.main.async { self.completeImage(output) }
  }

  private func completeImage(_ output: Data?) {
    guard let output else { complete(Self.imageError()); return }
    complete(FlutterStandardTypedData(bytes: output))
  }

  // Decode a bounded, orientation-correct thumbnail. Never read the original
  // image into a Dart byte array or persist its location or EXIF metadata.
  static func thumbnail(_ url: URL?, slot: String) -> Data? {
    guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let banner = slot == "banner"
    let evidence = slot == "evidence"
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: evidence ? 2048 : (banner ? 3200 : 1536),
      kCGImageSourceShouldCacheImmediately: true
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      return nil
    }
    let width = CGFloat(image.width), height = CGFloat(image.height)
    let size: CGSize
    let rect: CGRect
    if evidence {
      size = CGSize(width: max(1, width.rounded()), height: max(1, height.rounded()))
      rect = CGRect(origin: .zero, size: size)
    } else {
      let aspect: CGFloat = banner ? 3.2 : 1
      let limit: CGFloat = banner ? 1600 : 512
      let outWidth = min(limit, min(width, height * aspect)).rounded(.down)
      size = CGSize(width: outWidth, height: max(1, (outWidth / aspect).rounded()))
      guard size.width > 0 else { return nil }
      let scale = max(size.width / width, size.height / height)
      rect = CGRect(x: (size.width - width * scale) / 2, y: (size.height - height * scale) / 2,
                    width: width * scale, height: height * scale)
    }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.88) { ctx in
      UIColor.white.setFill()
      ctx.fill(CGRect(origin: .zero, size: size))
      UIImage(cgImage: image).draw(in: rect)
    }
  }
}

@available(iOS 14, *)
extension NativePickers: PHPickerViewControllerDelegate {
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let provider = results.first?.itemProvider else { complete(nil); return }
    let selectedSlot = slot
    // The temporary URL is valid only inside the provider's callback.
    provider.loadFileRepresentation(forTypeIdentifier: "public.image") { [weak self] url, _ in
      self?.encode(url, slot: selectedSlot)
    }
  }
}

private enum PickerFailure: Error { case invalid }

final class SelectedDocument {
  let id: String
  private let folder: URL
  private let partial: URL
  private let destination: URL
  private var descriptor: Int32 = -1
  private var scoped = false
  private var ownsPartial = false

  static func validName(_ text: String) -> Bool {
    !text.isEmpty && text != "." && text != ".." && text.utf8.count <= 255 &&
      text.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:").union(.controlCharacters)) == nil
  }

  init(folder: URL, name: String) throws {
    guard folder.isFileURL, Self.validName(name) else { throw PickerFailure.invalid }
    let transferId = UUID().uuidString
    id = transferId
    self.folder = folder
    destination = folder.appendingPathComponent(name)
    partial = folder.appendingPathComponent("EYPA-\(transferId).part")
    scoped = folder.startAccessingSecurityScopedResource()
    guard scoped else { throw PickerFailure.invalid }
    guard !FileManager.default.fileExists(atPath: destination.path) else {
      abort()
      throw PickerFailure.invalid
    }
    descriptor = Darwin.open(partial.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard descriptor >= 0 else {
      abort()
      throw PickerFailure.invalid
    }
    ownsPartial = true
  }

  func write(_ data: Data) throws {
    guard descriptor >= 0, data.count <= 64 * 1024 else { throw PickerFailure.invalid }
    try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
      guard let base = buffer.baseAddress else { return }
      var offset = 0
      while offset < buffer.count {
        let n = Darwin.write(descriptor, base.advanced(by: offset), buffer.count - offset)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { throw PickerFailure.invalid }
        offset += n
      }
    }
  }

  func finish() throws {
    guard descriptor >= 0, Darwin.fsync(descriptor) == 0 else { throw PickerFailure.invalid }
    let fd = descriptor
    descriptor = -1
    guard Darwin.close(fd) == 0 else { throw PickerFailure.invalid }
    try FileManager.default.moveItem(at: partial, to: destination)
    ownsPartial = false
    endScope()
  }

  private func endScope() {
    if scoped {
      folder.stopAccessingSecurityScopedResource()
      scoped = false
    }
  }

  func abort() {
    if descriptor >= 0 {
      Darwin.close(descriptor)
      descriptor = -1
    }
    if ownsPartial {
      try? FileManager.default.removeItem(at: partial)
      ownsPartial = false
    }
    endScope()
  }

  deinit { abort() }
}
