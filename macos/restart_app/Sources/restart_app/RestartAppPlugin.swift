import Cocoa
import FlutterMacOS

public class RestartAppPlugin: NSObject, FlutterPlugin {
  // All access occurs on the main thread. Keep this state process-wide because
  // a host can register the plugin with more than one Flutter engine.
  private static var relaunch: Relaunch?
  // True from an accepted request until the app answers whether it quits.
  private static var isQuitting = false
  private static var askedDart = false
  private static var quitDeadline = Date()
  private static var quitTimer: Timer?
  private static var powerOffObserver: NSObjectProtocol?

  // An app delegate can refuse to quit, finish some work, and then quit by
  // itself. The relaunch stays armed for this long after a refusal.
  private static let refusalGracePeriod: TimeInterval = 10

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "restart", binaryMessenger: registrar.messenger)
    let instance = RestartAppPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    // AppKit must be used on the main thread; hop explicitly in case the host
    // app routes platform channels through a custom task runner.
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

      guard !RestartAppPlugin.isQuitting else {
        result(
          FlutterError(
            code: "RESTART_ALREADY_IN_PROGRESS",
            message: "An application restart is already in progress.",
            details: nil
          ))
        return
      }

      do {
        try RestartAppPlugin.armRelaunch()
      } catch {
        result(
          FlutterError(
            code: "RESTART_FAILED", message: error.localizedDescription, details: nil))
        return
      }

      // Stop watching an earlier refusal. It must not cancel this request.
      RestartAppPlugin.quitTimer?.invalidate()
      RestartAppPlugin.isQuitting = true
      if structuredResult {
        result([
          "success": true,
          "mode": "process",
        ])
      } else {
        result("ok")
      }

      // Let the result reach Dart first. Quit from a timer: inside a main queue
      // block, a delegate that returns .terminateLater could never use the main
      // queue to reply, and the app would freeze.
      RunLoop.main.add(
        Timer(timeInterval: 0.1, repeats: false) { _ in RestartAppPlugin.quit() },
        forMode: .common)
    } else {
      result(FlutterMethodNotImplemented)
    }
  }

  /// Prepares to open the app again, or throws while the app can still stay open.
  private static func armRelaunch() throws {
    let bundle = Bundle.main
    guard let executable = bundle.executablePath,
      FileManager.default.isExecutableFile(atPath: executable)
    else {
      throw RelaunchError(
        errorDescription: "The app was moved or deleted while running. No executable at "
          + "\(bundle.executablePath ?? bundle.bundlePath).")
    }

    // A refused restart can still be armed. Use it again.
    if let relaunch = relaunch, relaunch.isWaiting {
      return
    }
    do {
      relaunch = try Relaunch(bundle: bundle)
    } catch {
      throw RelaunchError(
        errorDescription: "Could not prepare to open the app again: \(error.localizedDescription)")
    }
    if powerOffObserver == nil {
      powerOffObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
      ) { _ in
        cancelRestart("the user is logging out or shutting down")
      }
    }
  }

  /// Asks the app to quit, as the Quit menu item does. The app can decline.
  private static func quit() {
    guard let relaunch = relaunch else {
      isQuitting = false
      return
    }
    guard relaunch.isWaiting else {
      cancelRestart("the process that opens the app again ended")
      return
    }

    askedDart = false
    quitDeadline = Date() + refusalGracePeriod
    NSApp?.terminate(nil)

    // This runs only if the app did not quit, or did not quit yet. The timer
    // uses the default run loop mode, so it pauses while an alert is open.
    checkIfAppStaysOpen()
    guard self.relaunch != nil else { return }
    quitTimer?.invalidate()
    quitTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
      checkIfAppStaysOpen()
    }
  }

  private static func checkIfAppStaysOpen() {
    if isWaitingForDart {
      askedDart = true
      isQuitting = true
      return
    }
    if askedDart {
      cancelRestart("onExitRequested returned AppExitResponse.cancel")
      return
    }
    if NSApp?.windows.contains(where: { $0.attachedSheet != nil }) ?? false {
      // The app delegate is still asking the user.
      quitDeadline = Date() + refusalGracePeriod
      return
    }
    // The app delegate refused. Another request may ask it again.
    isQuitting = false
    if Date() >= quitDeadline {
      cancelRestart("the app delegate did not allow the app to quit")
    }
  }

  /// Whether Flutter is waiting for Dart to answer a request to quit.
  ///
  /// FlutterAppDelegate refuses the first request, asks Dart, and quits again
  /// if Dart agrees. Flutter has no public API that reports the answer. Without
  /// this property, the grace period starts when Dart is asked.
  ///
  /// value(forKey:) raises an exception for a key that the class itself does not
  /// have. SwiftUI's app delegate only forwards to the host's delegate, but
  /// responds(to:) is true for it, so ask the class.
  private static var isWaitingForDart: Bool {
    guard let delegate = NSApp?.delegate as? NSObject,
      type(of: delegate).instancesRespond(to: NSSelectorFromString("terminationHandler")),
      let handler = delegate.value(forKey: "terminationHandler") as? NSObject,
      type(of: handler).instancesRespond(to: NSSelectorFromString("shouldTerminate"))
    else {
      return false
    }
    return handler.value(forKey: "shouldTerminate") as? Bool ?? false
  }

  /// Keeps the app open and makes sure that a later quit does not reopen it.
  private static func cancelRestart(_ reason: String) {
    quitTimer?.invalidate()
    quitTimer = nil
    isQuitting = false
    if let relaunch = relaunch {
      NSLog("[restart_app] Restart cancelled: \(reason).")
      relaunch.cancel()
    }
    relaunch = nil
  }
}

private struct RelaunchError: LocalizedError {
  let errorDescription: String?
}

/// Opens the app again after this process is gone.
///
/// The new copy must not start earlier. It would load data that this one has
/// not saved yet, and an app that allows one running copy would close it.
/// A shell waits for the end of its input, which comes when this process ends
/// for any reason, including a crash while quitting. It runs in the app's
/// sandbox and keeps nothing else from the app.
private final class Relaunch {
  // $0 is the app and $1 is this process. A line of input cancels the relaunch.
  // While macOS still lists the old copy of an app that prohibits multiple
  // instances, `open` succeeds without opening anything.
  private static let script = """
    read -r cancelled && exit 0
    tries=0
    while [ $tries -lt 50 ] && [ -n "$(/usr/bin/lsappinfo find "pid=$1")" ]; do
      tries=$((tries + 1))
      /bin/sleep 0.1
    done
    tries=0
    until /usr/bin/open -n -a "$0"; do
      tries=$((tries + 1))
      [ $tries -lt 10 ] || exit 1
      /bin/sleep 0.5
    done
    """

  private let shell = Process()
  private let input = Pipe()

  init(bundle: Bundle) throws {
    // Another process that the app starts must not keep the input open.
    let writer = input.fileHandleForWriting.fileDescriptor
    _ = fcntl(writer, F_SETFD, FD_CLOEXEC)
    _ = fcntl(writer, F_SETNOSIGPIPE, 1)

    shell.executableURL = URL(fileURLWithPath: "/bin/sh")
    shell.arguments = [
      "-c", Relaunch.script, bundle.bundlePath,
      String(ProcessInfo.processInfo.processIdentifier),
    ]
    // `open` passes its environment on. Start the app with the default one.
    shell.environment = [:]
    shell.standardInput = input
    shell.standardOutput = FileHandle.nullDevice
    shell.standardError = FileHandle.nullDevice
    try shell.run()
    input.fileHandleForReading.closeFile()
  }

  var isWaiting: Bool { shell.isRunning }

  func cancel() {
    _ = write(input.fileHandleForWriting.fileDescriptor, "\n", 1)
    input.fileHandleForWriting.closeFile()
  }
}
