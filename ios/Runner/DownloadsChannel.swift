import Flutter
import QuickLook
import UIKit
import UniformTypeIdentifiers

/// Copies finished files to the app's Documents folder, which the Files app shows, and opens them.
/// Dart side: download_saver.dart. Android side: DownloadsChannel.kt.
final class DownloadsChannel: NSObject, QLPreviewControllerDataSource {
  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "student_shell.downloads")
  private var previewed: URL?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "student_shell/downloads", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "save":
      guard let path = arguments["path"] as? String, let name = arguments["name"] as? String,
        let mimeType = arguments["mimeType"] as? String
      else { return result(FlutterError(code: "bad_arguments", message: nil, details: nil)) }
      queue.async {
        let answer: Any
        do {
          let folder = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
          let saved = try Self.save(URL(fileURLWithPath: path), name: name, mimeType: mimeType, to: folder)
          answer = ["name": saved.lastPathComponent, "uri": saved.absoluteString]
        } catch {
          answer = FlutterError(code: "save_failed", message: error.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(answer) }
      }
    case "open":
      result((arguments["uri"] as? String).flatMap(URL.init(string:)).map(open) ?? false)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Never replaces a file: a second `a.pdf` becomes `a (1).pdf`.
  static func save(_ file: URL, name: String, mimeType: String, to folder: URL) throws -> URL {
    var fullName = name
    if (name as NSString).pathExtension.isEmpty,
      let type = UTType(mimeType: mimeType)?.preferredFilenameExtension
    {
      fullName += ".\(type)"
    }
    let base = (fullName as NSString).deletingPathExtension
    let ending = (fullName as NSString).pathExtension
    var target = folder.appendingPathComponent(fullName)
    var number = 0
    while FileManager.default.fileExists(atPath: target.path) {
      number += 1
      target = folder.appendingPathComponent("\(base) (\(number))" + (ending.isEmpty ? "" : ".\(ending)"))
    }
    try FileManager.default.copyItem(at: file, to: target)
    return target
  }

  private func open(_ url: URL) -> Bool {
    guard url.isFileURL, FileManager.default.fileExists(atPath: url.path), let presenter = Self.topController()
    else { return false }
    if QLPreviewController.canPreview(url as NSURL) {
      previewed = url
      let preview = QLPreviewController()
      preview.dataSource = self
      presenter.present(preview, animated: true)
    } else {
      let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
      // An iPad shows this in a popover, which needs an anchor.
      share.popoverPresentationController?.sourceView = presenter.view
      share.popoverPresentationController?.sourceRect = CGRect(
        x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY - 1, width: 1, height: 1)
      presenter.present(share, animated: true)
    }
    return true
  }

  private static func topController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
    var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }

  func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewed == nil ? 0 : 1 }

  func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
    (previewed ?? URL(fileURLWithPath: "/")) as NSURL
  }
}
