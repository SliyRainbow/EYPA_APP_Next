import Flutter
import UIKit
import Security
import AVFoundation
import MediaPlayer
import ImageIO

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var nativePickers: NativePickers?
  private var credentialsChannel: FlutterMethodChannel?
  private var sharingChannel: FlutterMethodChannel?
  private var oauthChannel: FlutterMethodChannel?
  private var preferencesChannel: FlutterMethodChannel?
  private var mediaSessionChannel: FlutterMethodChannel?
  private var remoteCommandsConfigured = false
  private var artworkRevision = 0
  private let artworkQueue: OperationQueue = {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    queue.qualityOfService = .utility
    return queue
  }()
  private var nowPlayingInfo: [String: Any] = [:]
  private var pendingOAuthCallback: String?
  private var oauthListening = false
  private let credentialsQueue = DispatchQueue(label: "cn.eqmemory.eypa.credentials")
  private var oauthScheme: String {
    let bundleId = Bundle.main.bundleIdentifier ?? ""
    return bundleId.hasSuffix(".preview") || bundleId.hasSuffix(".flutterpreview") ? "eypa-dev" : "eypa"
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let launchUrl = launchOptions?[.url] as? URL {
      _ = captureOAuthCallback(launchUrl)
    }
    if let controller = window?.rootViewController as? FlutterViewController {
      nativePickers = NativePickers(controller: controller)
      oauthChannel = FlutterMethodChannel(name: "cn.eqmemory.eypa/oauth", binaryMessenger: controller.binaryMessenger)
      oauthChannel?.setMethodCallHandler { [weak self] call, result in
        guard let self else { return }
        switch call.method {
        case "callbackUri":
          result("\(self.oauthScheme)://oauth/callback")
        case "consumeInitialCallback":
          self.oauthListening = true
          let initial = self.pendingOAuthCallback
          self.pendingOAuthCallback = nil
          result(initial)
        case "openBrowser":
          guard let args = call.arguments as? [String: Any],
            let text = args["url"] as? String, text.utf16.count <= 4096,
            let url = URL(string: text), url.scheme == "https", url.host?.isEmpty == false,
            url.user == nil, url.password == nil, url.fragment == nil else {
            result(FlutterError(code: "oauth_browser", message: "授权地址无效", details: nil)); return
          }
          UIApplication.shared.open(url, options: [:]) { opened in
            if opened { result(nil) }
            else { result(FlutterError(code: "oauth_browser", message: "无法打开系统浏览器", details: nil)) }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      sharingChannel = FlutterMethodChannel(name: "cn.eqmemory.eypa/sharing", binaryMessenger: controller.binaryMessenger)
      sharingChannel?.setMethodCallHandler { [weak controller] call, result in
        guard call.method == "shareLink" else { result(FlutterMethodNotImplemented); return }
        guard let controller, controller.presentedViewController == nil,
          let args = call.arguments as? [String: Any],
          let text = args["url"] as? String, text.utf16.count <= 8192,
          let url = URL(string: text), url.scheme == "https", url.host?.isEmpty == false,
          url.user == nil, url.password == nil,
          let title = args["title"] as? String, !title.isEmpty, title.utf16.count <= 600 else {
          result(FlutterError(code: "sharing", message: "系统分享暂不可用", details: nil)); return
        }
        let sheet = UIActivityViewController(activityItems: [title, url], applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
          popover.sourceView = controller.view
          popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1, height: 1)
          popover.permittedArrowDirections = []
        }
        controller.present(sheet, animated: true) { result(nil) }
      }
      credentialsChannel = FlutterMethodChannel(name: "cn.eqmemory.eypa/credentials", binaryMessenger: controller.binaryMessenger)
      credentialsChannel?.setMethodCallHandler { [weak self] call, result in
        guard let self else { return }
        self.credentialsQueue.async {
          do {
            let value = try self.handleCredentials(call)
            DispatchQueue.main.async { result(value) }
          } catch {
            DispatchQueue.main.async { result(FlutterError(code: "secure_storage", message: "安全存储不可用", details: nil)) }
          }
        }
      }
      preferencesChannel = FlutterMethodChannel(name: "cn.eqmemory.eypa/preferences", binaryMessenger: controller.binaryMessenger)
      preferencesChannel?.setMethodCallHandler { call, result in
        switch call.method {
        case "read":
          result(UserDefaults.standard.string(forKey: "eypa.ui_settings.v1"))
        case "write":
          guard let args = call.arguments as? [String: Any],
            let json = args["json"] as? String, json.utf16.count <= 16384 else {
            result(FlutterError(code: "preferences", message: "偏好数据无效", details: nil)); return
          }
          UserDefaults.standard.set(json, forKey: "eypa.ui_settings.v1")
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
      mediaSessionChannel = FlutterMethodChannel(name: "cn.eqmemory.eypa/media_session", binaryMessenger: controller.binaryMessenger)
      mediaSessionChannel?.setMethodCallHandler { [weak self] call, result in
        guard let self else { result(nil); return }
        self.handleMediaSession(call, result: result)
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if captureOAuthCallback(url) { return true }
    return super.application(app, open: url, options: options)
  }

  private func captureOAuthCallback(_ url: URL) -> Bool {
    let raw = url.absoluteString
    guard raw.utf16.count <= 4096,
      url.scheme == oauthScheme,
      url.host == "oauth",
      url.path == "/callback",
      url.user == nil,
      url.password == nil,
      url.fragment == nil else {
      return false
    }
    if oauthListening, let channel = oauthChannel {
      DispatchQueue.main.async { channel.invokeMethod("onCallback", arguments: raw) }
    } else {
      pendingOAuthCallback = raw
    }
    return true
  }

  private func handleCredentials(_ call: FlutterMethodCall) throws -> Any? {
    let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Bundle.main.bundleIdentifier ?? "com.eypa.app.preview",
      kSecAttrAccount as String: "eypa.session.v1",
      kSecAttrSynchronizable as String: false]
    switch call.method {
    case "read":
      var search = query
      search[kSecReturnData as String] = true
      search[kSecMatchLimit as String] = kSecMatchLimitOne
      var item: CFTypeRef?
      let status = SecItemCopyMatching(search as CFDictionary, &item)
      if status == errSecItemNotFound { return nil }
      guard status == errSecSuccess, let bytes = item as? Data,
        let token = String(data: bytes, encoding: .utf8), validToken(token) else { throw CredentialError.storage }
      return token
    case "write":
      guard let args = call.arguments as? [String: Any], let token = args["token"] as? String,
        validToken(token), let bytes = token.data(using: .utf8) else { throw CredentialError.storage }
      let attributes: [String: Any] = [kSecValueData as String: bytes,
        kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
      let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
      if status == errSecItemNotFound {
        guard SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw CredentialError.storage }
      } else if status != errSecSuccess { throw CredentialError.storage }
      return nil
    case "clear":
      let status = SecItemDelete(query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialError.storage }
      return nil
    default: return FlutterMethodNotImplemented
    }
  }
  private func validToken(_ token: String) -> Bool {
    !token.isEmpty && token.utf16.count <= 4096 &&
      token.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value != 127 }
  }
  private enum CredentialError: Error { case storage }

  private func sendMediaCommand(_ command: String) {
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.nowPlayingInfo.isEmpty else { return }
      self.mediaSessionChannel?.invokeMethod("onCommand", arguments: command)
    }
  }

  @objc private func audioInterrupted(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber,
      AVAudioSession.InterruptionType(rawValue: raw.uintValue) == .began else { return }
    sendMediaCommand("pause")
  }

  @objc private func audioRouteChanged(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber,
      AVAudioSession.RouteChangeReason(rawValue: raw.uintValue) == .oldDeviceUnavailable else { return }
    sendMediaCommand("pause")
  }

  private func configureRemoteCommandsIfNeeded() {
    guard !remoteCommandsConfigured else { return }
    remoteCommandsConfigured = true
    let notifications = NotificationCenter.default
    notifications.addObserver(self, selector: #selector(audioInterrupted(_:)),
      name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance())
    notifications.addObserver(self, selector: #selector(audioRouteChanged(_:)),
      name: AVAudioSession.routeChangeNotification, object: AVAudioSession.sharedInstance())
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.playCommand.addTarget { [weak self] _ in
      self?.sendMediaCommand("play")
      return .success
    }
    center.pauseCommand.isEnabled = true
    center.pauseCommand.addTarget { [weak self] _ in
      self?.sendMediaCommand("pause")
      return .success
    }
    center.stopCommand.addTarget { [weak self] _ in
      self?.sendMediaCommand("stop")
      return .success
    }
    center.togglePlayPauseCommand.isEnabled = true
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.sendMediaCommand("toggle")
      return .success
    }
    center.changePlaybackPositionCommand.isEnabled = true
    center.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
        return .commandFailed
      }
      let ms = max(0, Int((posEvent.positionTime * 1000.0).rounded()))
      self?.sendMediaCommand("seek:\(ms)")
      return .success
    }
    center.previousTrackCommand.addTarget { [weak self] _ in
      self?.sendMediaCommand("previous")
      return .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      self?.sendMediaCommand("next")
      return .success
    }
  }

  private func updateArtwork(_ bytes: Data?) {
    artworkRevision += 1
    let revision = artworkRevision
    artworkQueue.cancelAllOperations()
    nowPlayingInfo[MPMediaItemPropertyArtwork] = nil
    guard let bytes, !bytes.isEmpty, bytes.count <= 1024 * 1024 else { return }
    artworkQueue.addOperation { [weak self] in
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 512,
        kCGImageSourceShouldCacheImmediately: true
      ]
      guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
        let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.artworkRevision == revision else { return }
        let image = UIImage(cgImage: bitmap)
        self.nowPlayingInfo[MPMediaItemPropertyArtwork] =
          MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = self.nowPlayingInfo
      }
    }
  }

  private func handleMediaSession(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "updateMetadata":
      configureRemoteCommandsIfNeeded()
      let args = call.arguments as? [String: Any] ?? [:]
      let title = (args["title"] as? String) ?? "EYPA"
      let artist = (args["artist"] as? String) ?? ""
      let album = (args["album"] as? String) ?? ""
      let durationMs = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
      let canPrev = (args["canSkipPrevious"] as? Bool) ?? false
      let canNext = (args["canSkipNext"] as? Bool) ?? false

      let center = MPRemoteCommandCenter.shared()
      center.previousTrackCommand.isEnabled = canPrev
      center.nextTrackCommand.isEnabled = canNext

      nowPlayingInfo[MPMediaItemPropertyTitle] = title
      nowPlayingInfo[MPMediaItemPropertyArtist] = artist
      nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = album
      nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = durationMs > 0 ? durationMs / 1000.0 : nil
      updateArtwork((args["artwork"] as? FlutterStandardTypedData)?.data)
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
      result(nil)

    case "updatePlaybackState":
      configureRemoteCommandsIfNeeded()
      let args = call.arguments as? [String: Any] ?? [:]
      let playing = (args["playing"] as? Bool) ?? false
      let posMs = (args["positionMs"] as? NSNumber)?.doubleValue ?? 0
      let durMs = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
      if playing {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
      }
      nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(0.0, posMs / 1000.0)
      nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1.0 : 0.0
      if durMs > 0 {
        nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = durMs / 1000.0
      }
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
      result(nil)

    case "deactivate":
      artworkRevision += 1
      artworkQueue.cancelAllOperations()
      nowPlayingInfo.removeAll()
      MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      result(nil)

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
