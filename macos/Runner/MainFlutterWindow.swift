import Cocoa
import FlutterMacOS
import ImageIO
import Vision

class MainFlutterWindow: NSWindow {
  private var documentChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    documentChannel = FlutterMethodChannel(
      name: "cn.qkfintech.zhiban/local-documents",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    documentChannel?.setMethodCallHandler { call, result in
      guard call.method == "recognizeCreatorImage" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let bytes = call.arguments as? FlutterStandardTypedData,
            bytes.data.count <= 10 * 1024 * 1024 else {
        result(FlutterError(code: "invalid_image", message: "图片不能超过 10 MiB", details: nil))
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let text = try Self.recognizeCreatorImage(bytes.data)
          DispatchQueue.main.async { result(text) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "image_ocr_failed", message: "无法识别这张图片的文字", details: nil))
          }
        }
      }
    }

    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.center()
    self.styleMask.insert(.fullSizeContentView)

    super.awakeFromNib()
  }

  private static func recognizeCreatorImage(_ data: Data) throws -> String {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
          let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
          let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
          (1...8000).contains(width), (1...8000).contains(height),
          width * height <= 24_000_000 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    let supported = try request.supportedRecognitionLanguages()
    let preferred = ["zh-Hans", "zh-Hant", "en-US"].filter(supported.contains)
    if !preferred.isEmpty { request.recognitionLanguages = preferred }
    try VNImageRequestHandler(data: data).perform([request])
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    return String(lines.joined(separator: "\n").prefix(6000))
  }

  override func performClose(_ sender: Any?) {
    self.orderOut(sender)
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseUp, event.clickCount == 2 {
      let titleBarHeight: CGFloat = 40
      if event.locationInWindow.y >= self.frame.height - titleBarHeight {
        self.performZoom(nil)
        return
      }
    }
    super.sendEvent(event)
  }
}
