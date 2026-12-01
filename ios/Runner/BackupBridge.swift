import Flutter
import UIKit
import UniformTypeIdentifiers

/// Native iOS `.odot` offline backup exporter (UIActivityViewController) and
/// importer (UIDocumentPickerViewController) for `com.alldotstudios.odot/backup_bridge`.
final class BackupBridge: NSObject, UIDocumentPickerDelegate {
  private static let channelName = "com.alldotstudios.odot/backup_bridge"

  private var channel: FlutterMethodChannel?
  private var pendingPickResult: FlutterResult?

  func attach(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: Self.channelName,
      binaryMessenger: messenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
    self.channel = channel
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "shareBackupFile":
      guard let args = call.arguments as? [String: Any],
            let fileName = args["fileName"] as? String else {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "Expected fileName and filePath/jsonContent",
            details: nil
          )
        )
        return
      }
      let filePath = args["filePath"] as? String
      let jsonContent = args["jsonContent"] as? String
      shareBackupFile(
        fileName: fileName,
        filePath: filePath,
        jsonContent: jsonContent,
        result: result
      )
    case "pickBackupFile":
      pickBackupFile(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func shareBackupFile(
    fileName: String,
    filePath: String?,
    jsonContent: String?,
    result: @escaping FlutterResult
  ) {
    let safeName = (fileName as NSString).lastPathComponent
    let fileUrl: URL
    if let filePath, !filePath.isEmpty, FileManager.default.fileExists(atPath: filePath) {
      fileUrl = URL(fileURLWithPath: filePath)
    } else if let jsonContent {
      let tempUrl = FileManager.default.temporaryDirectory
        .appendingPathComponent(safeName.isEmpty ? "odot_backup.odot" : safeName)
      do {
        guard let data = jsonContent.data(using: .utf8) else {
          result(
            FlutterError(
              code: "ENCODING_ERROR",
              message: "Unable to encode backup as UTF-8",
              details: nil
            )
          )
          return
        }
        try data.write(to: tempUrl, options: [.atomic])
        fileUrl = tempUrl
      } catch {
        result(
          FlutterError(
            code: "WRITE_ERROR",
            message: error.localizedDescription,
            details: nil
          )
        )
        return
      }
    } else {
      result(
        FlutterError(
          code: "INVALID_ARGS",
          message: "Missing backup filePath or jsonContent",
          details: nil
        )
      )
      return
    }

    DispatchQueue.main.async {
      guard let presenter = Self.topMostViewController() else {
        result(
          FlutterError(
            code: "NO_PRESENTER",
            message: "Unable to locate active view controller",
            details: nil
          )
        )
        return
      }

      let activityVC = UIActivityViewController(
        activityItems: [fileUrl],
        applicationActivities: nil
      )
      if let popover = activityVC.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(
          x: presenter.view.bounds.midX,
          y: presenter.view.bounds.midY,
          width: 1,
          height: 1
        )
        popover.permittedArrowDirections = []
      }

      presenter.present(activityVC, animated: true) {
        result(true)
      }
    }
  }

  private func pickBackupFile(result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      if let stale = self.pendingPickResult {
        stale(nil)
        self.pendingPickResult = nil
      }

      guard let presenter = Self.topMostViewController() else {
        result(
          FlutterError(
            code: "NO_PRESENTER",
            message: "Unable to locate active view controller",
            details: nil
          )
        )
        return
      }

      self.pendingPickResult = result

      var contentTypes: [UTType] = [.json, .plainText, .data]
      if let odotType = UTType(filenameExtension: "odot") {
        contentTypes.insert(odotType, at: 0)
      }

      let picker = UIDocumentPickerViewController(
        forOpeningContentTypes: contentTypes,
        asCopy: true
      )
      picker.delegate = self
      picker.allowsMultipleSelection = false
      presenter.present(picker, animated: true)
    }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard let callback = pendingPickResult else { return }
    pendingPickResult = nil

    guard let pickedUrl = urls.first else {
      callback(nil)
      return
    }

    let scoped = pickedUrl.startAccessingSecurityScopedResource()
    defer {
      if scoped {
        pickedUrl.stopAccessingSecurityScopedResource()
      }
    }

    do {
      let raw = try String(contentsOf: pickedUrl, encoding: .utf8)
      callback(raw)
    } catch {
      callback(
        FlutterError(
          code: "READ_ERROR",
          message: error.localizedDescription,
          details: nil
        )
      )
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard let callback = pendingPickResult else { return }
    pendingPickResult = nil
    callback(nil)
  }

  private static func topMostViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes
      .flatMap { $0.windows }
      .first { $0.isKeyWindow }
      ?? scenes.first?.windows.first

    var current = keyWindow?.rootViewController
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }
}
