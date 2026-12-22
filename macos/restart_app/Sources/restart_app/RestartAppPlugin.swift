import Cocoa
import FlutterMacOS

public class RestartAppPlugin: NSObject, FlutterPlugin {
  // All access occurs on the main queue. Keep this process-wide because a host
  // can register the plugin with more than one Flutter engine.
  private static var restartPending = false
  // The copy that an accepted restart opened. The old copy can outlive it when
  // the user cancels quitting.
  private static var replacement: NSRunningApplication?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "restart", binaryMessenger: registrar.messenger)
    let instance = RestartAppPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    // NSWorkspace and NSApp must be used on the main thread; hop explicitly in
    // case the host app routes platform channels through a custom task runner.
    DispatchQueue.main.async {
      self.handleOnMain(call, result: result)
    }
  }

  private func handleOnMain(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "restartCapability" {
      result([
        "fullProcessRestart": true,
        "flutterEngineRestart": false,
        "notificationFallback": false,
        "engineRestartConfigured": false,
        "platformDefaultMode": "process",
        "reason": NSNull(),
      ])
    } else if call.method == "restartApp" {
      let args = call.arguments as? [String: Any] ?? [:]
      let mode = args["mode"] as? String ?? "platformDefault"
      let structuredResult = args["structuredResult"] as? Bool ?? false

      if mode != "platformDefault" && mode != "process" {
        result(
          FlutterError(
            code: "UNSUPPORTED_RESTART_MODE",
            message: "Restart mode '\(mode)' is not supported on macOS.",
            details: nil
          ))
        return
      }

      if let replacement = RestartAppPlugin.replacement, replacement.isTerminated {
        RestartAppPlugin.finishRestart()
      }

      guard !RestartAppPlugin.restartPending else {
        result(
          FlutterError(
            code: "RESTART_ALREADY_IN_PROGRESS",
            message: "An application restart is already in progress.",
            details: nil
          ))
        return
      }
      RestartAppPlugin.restartPending = true

      let url = Bundle.main.bundleURL
      let config = NSWorkspace.OpenConfiguration()
      config.createsNewApplicationInstance = true
      // NSApp.terminate(nil) uses AppKit's termination sequence. The app
      // delegate can postpone or cancel it, for example to save a document.
      NSWorkspace.shared.openApplication(at: url, configuration: config) { application, error in
        DispatchQueue.main.async {
          if let error = error {
            RestartAppPlugin.fail(
              "Failed to launch new application instance: \(error.localizedDescription)", result)
            return
          }
          guard let application = application else {
            RestartAppPlugin.fail("The new application instance did not launch.", result)
            return
          }
          // An app that prohibits multiple instances gets itself back here.
          guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            RestartAppPlugin.fail(
              "macOS did not open a second instance. The app may prohibit multiple instances "
                + "with LSMultipleInstancesProhibited.", result)
            return
          }

          // An app that checks for another running copy closes the new one right
          // away. Quitting then would leave the user without the app.
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard !application.isTerminated else {
              RestartAppPlugin.fail(
                "The new application instance quit while starting. The app may allow only one "
                  + "running instance.", result)
              return
            }

            RestartAppPlugin.replacement = application
            if structuredResult {
              result([
                "success": true,
                "mode": "process",
              ])
            } else {
              result("ok")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
              guard !application.isTerminated else {
                NSLog("[restart_app] Restart aborted: the new instance quit while starting.")
                RestartAppPlugin.finishRestart()
                return
              }
              // Retain the guard if the host vetoes termination. A replacement
              // already exists, so retrying would create another instance.
              NSApp?.terminate(nil)
            }
          }
        }
      }
    } else {
      result(FlutterMethodNotImplemented)
    }
  }
  private static func finishRestart() {
    restartPending = false
    replacement = nil
  }

  private static func fail(_ message: String, _ result: FlutterResult) {
    finishRestart()
    result(FlutterError(code: "RESTART_FAILED", message: message, details: nil))
  }
}
