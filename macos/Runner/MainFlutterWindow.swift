import Cocoa
import FlutterMacOS
import ImageIO
import Vision
import WebKit

class MainFlutterWindow: NSWindow, WKNavigationDelegate {
  private var documentChannel: FlutterMethodChannel?
  private var cookieWarmupWebView: WKWebView?
  private var cookieStoreReady = false
  private var cookieStoreWaiters: [() -> Void] = []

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
    documentChannel?.setMethodCallHandler { [weak self] call, result in
      if call.method == "ensureWebKitCookieStoreReady" {
        guard let self else {
          result(true)
          return
        }
        if self.cookieStoreReady {
          result(true)
          return
        }
        self.cookieStoreWaiters.append { result(true) }
        self.warmUpWebKitCookieStore()
        return
      }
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
    warmUpWebKitCookieStore()
  }

  /// Hydrate WKWebsiteDataStore's persistent cookies on launch before Dart checks login state.
  private func warmUpWebKitCookieStore() {
    if cookieStoreReady { return }
    if cookieWarmupWebView == nil {
      let config = WKWebViewConfiguration()
      config.websiteDataStore = .default()
      let webView = WKWebView(frame: .zero, configuration: config)
      webView.navigationDelegate = self
      cookieWarmupWebView = webView
      webView.loadHTMLString("<!doctype html>", baseURL: URL(string: "https://www.douyin.com/"))
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
        self?.completeCookieStoreWarmup()
      }
    }
  }

  private func completeCookieStoreWarmup() {
    guard !cookieStoreReady else { return }
    cookieStoreReady = true
    let waiters = cookieStoreWaiters
    cookieStoreWaiters.removeAll()
    for waiter in waiters {
      waiter()
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard webView === cookieWarmupWebView else { return }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] _ in
      DispatchQueue.main.async {
        self?.completeCookieStoreWarmup()
      }
    }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    guard webView === cookieWarmupWebView else { return }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] _ in
      DispatchQueue.main.async {
        self?.completeCookieStoreWarmup()
      }
    }
  }

  func webView(
    _ webView: WKWebView,
    didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) {
    guard webView === cookieWarmupWebView else { return }
    WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] _ in
      DispatchQueue.main.async {
        self?.completeCookieStoreWarmup()
      }
    }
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
