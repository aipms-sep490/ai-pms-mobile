import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PdfPreview") else { return }
    FlutterMethodChannel(name: "ai_pms/pdf", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { call, result in
        guard call.method == "view", let args = call.arguments as? [String: Any],
          let bytes = args["data"] as? FlutterStandardTypedData,
          let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
          result(FlutterError(code: "pdf", message: "Preview unavailable", details: nil))
          return
        }
        let controller = UIViewController()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let browser = WKWebView(frame: .zero, configuration: config)
        controller.view = browser
        let page = args["page"] as? Int ?? 1
        browser.load(bytes.data, mimeType: "application/pdf", characterEncodingName: "utf-8",
          baseURL: URL(string: "about:blank#page=\(page)")!)
        root.present(controller, animated: true)
        result(nil)
      }
  }
}
