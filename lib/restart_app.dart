import 'package:flutter/services.dart';

/// Restart behavior requested by the caller.
enum RestartMode {
  /// Uses the default restart method for the current platform.
  platformDefault,

  /// Recreates the Flutter engine in the same native process where supported.
  ///
  /// This is currently used by iOS when the host app has configured engine
  /// restart. It is not a full native process restart.
  flutterEngine,

  /// Requests a native process relaunch where the platform supports it.
  process,

  /// iOS-only legacy fallback that schedules a local notification, exits, and
  /// requires the user to tap the notification to reopen the app.
  notificationFallback,
}

/// Describes restart behavior available on the current platform.
class RestartCapability {
  /// Creates a restart capability description.
  const RestartCapability({
    required this.fullProcessRestart,
    required this.flutterEngineRestart,
    required this.notificationFallback,
    required this.engineRestartConfigured,
    required this.platformDefaultMode,
    this.reason,
  });

  /// Whether this platform supports a native process restart.
  ///
  /// Linux replaces the running program while keeping the same process ID.
  final bool fullProcessRestart;

  /// Whether this platform can recreate Flutter in the current native process.
  final bool flutterEngineRestart;

  /// Whether notification fallback is available on the current platform.
  final bool notificationFallback;

  /// Whether Flutter engine restart has been configured by the host app.
  final bool engineRestartConfigured;

  /// The behavior used by [RestartMode.platformDefault].
  final RestartMode platformDefaultMode;

  /// Optional explanation when a capability is unavailable or limited.
  final String? reason;

  /// Creates [RestartCapability] from a platform channel response.
  factory RestartCapability.fromMap(Map<dynamic, dynamic> map) {
    return RestartCapability(
      fullProcessRestart: map['fullProcessRestart'] == true,
      flutterEngineRestart: map['flutterEngineRestart'] == true,
      notificationFallback: map['notificationFallback'] == true,
      engineRestartConfigured: map['engineRestartConfigured'] == true,
      platformDefaultMode: _parseRestartMode(map['platformDefaultMode']),
      reason: map['reason']?.toString(),
    );
  }
}

/// Structured result returned by [Restart.restartApp].
class RestartResult {
  /// Creates a restart result.
  const RestartResult({
    required this.success,
    required this.mode,
    this.code,
    this.message,
  });

  /// Whether the platform accepted and initiated the requested restart.
  final bool success;

  /// The resolved mode on success, or the requested mode on failure.
  final RestartMode mode;

  /// Platform-specific error code, when [success] is false.
  final String? code;

  /// Platform-specific error message, when [success] is false.
  final String? message;

  /// Creates a successful result.
  factory RestartResult.ok(RestartMode mode) {
    return RestartResult(success: true, mode: mode);
  }

  /// Creates [RestartResult] from a platform channel response.
  ///
  /// When the platform response carries an unrecognized mode, [fallbackMode]
  /// is used instead of silently reporting [RestartMode.platformDefault].
  factory RestartResult.fromMap(
    Map<dynamic, dynamic> map, {
    RestartMode fallbackMode = RestartMode.platformDefault,
  }) {
    return RestartResult(
      success: map['success'] == true,
      mode: _parseRestartMode(map['mode'], fallback: fallbackMode),
      code: map['code']?.toString(),
      message: map['message']?.toString(),
    );
  }

  /// Creates a failed result from a platform exception.
  factory RestartResult.error(PlatformException error, RestartMode mode) {
    return RestartResult(
      success: false,
      mode: mode,
      code: error.code,
      message: error.message,
    );
  }
}

/// Restarts Flutter apps on Android, iOS, web, macOS, Linux, and Windows.
class Restart {
  static const MethodChannel _channel = MethodChannel('restart');

  /// Whether Flutter can send platform messages from this isolate yet.
  static bool get _isReady {
    try {
      _channel.binaryMessenger;
      return true;
    } catch (_) {
      // The error type depends on the build mode and the isolate.
      return false;
    }
  }

  static const _notReadyMessage =
      'Flutter is not initialized in this isolate. Call '
      'WidgetsFlutterBinding.ensureInitialized() first, and request the '
      'restart from the main isolate.';

  /// Returns the restart behavior available on the current platform.
  static Future<RestartCapability> restartCapability() async {
    if (!_isReady) {
      return _unavailableCapability(_notReadyMessage);
    }

    try {
      final result = await _channel.invokeMethod<dynamic>('restartCapability');
      if (result == null || result is Map) {
        return RestartCapability.fromMap(result as Map? ?? const {});
      }
      return _unavailableCapability(
          'Unexpected restart capability result: $result');
    } on PlatformException catch (error) {
      return _unavailableCapability(error.message ?? error.code);
    } on MissingPluginException catch (error) {
      return _unavailableCapability(
          error.message ?? 'Restart plugin is not registered.');
    }
  }

  static RestartCapability _unavailableCapability(String reason) {
    return RestartCapability(
      fullProcessRestart: false,
      flutterEngineRestart: false,
      notificationFallback: false,
      engineRestartConfigured: false,
      platformDefaultMode: RestartMode.platformDefault,
      reason: reason,
    );
  }

  /// Requests an app restart and returns its acceptance or error details.
  ///
  /// Uses the platform's default restart method. Pass [mode] to request
  /// [RestartMode.process], [RestartMode.flutterEngine], or
  /// [RestartMode.notificationFallback].
  ///
  /// On web, null or empty [webOrigin] reloads the whole Flutter app at the
  /// same browser URL. The app's router determines which screen appears.
  /// A hash-only value such as `#/home` updates the fragment and reloads,
  /// adding a history entry when the fragment changes. Other values resolve
  /// against `document.baseURI`, including any HTML `base` element. A full or
  /// relative URL targeting the same document replaces the current history
  /// entry and reloads, even when only the fragment changes. A different
  /// document uses location replacement without adding a history entry.
  ///
  /// The [notificationTitle] and [notificationBody] parameters customize
  /// [RestartMode.notificationFallback]. They do not make
  /// [RestartMode.platformDefault] use the notification fallback.
  ///
  /// The [forceKill] parameter is Android-only. When true, the old process is
  /// terminated after requesting the activity launch. [RestartMode.process]
  /// enables this path automatically on Android.
  ///
  /// A failed result has a [RestartResult.code] and leaves the app running. The
  /// API reference in the documentation lists the codes.
  ///
  /// A successful result means the platform accepted and initiated the
  /// restart. On native platforms, replacement work runs after the native
  /// response is sent. A deferred failure is logged natively and cannot change
  /// the result already returned to Dart. On macOS, the app can still decline to
  /// quit, for example in `AppLifecycleListener.onExitRequested`. It then stays
  /// open, and another request is allowed. If it closes within 10 seconds of the
  /// refusal, it opens again.
  static Future<RestartResult> restartApp({
    RestartMode mode = RestartMode.platformDefault,
    String? webOrigin,
    String? notificationTitle,
    String? notificationBody,
    bool forceKill = false,
  }) async {
    final args = _restartArgs(
      mode: mode,
      webOrigin: webOrigin,
      notificationTitle: notificationTitle,
      notificationBody: notificationBody,
      forceKill: forceKill,
    );

    if (!_isReady) {
      return RestartResult(
        success: false,
        mode: mode,
        code: 'NOT_INITIALIZED',
        message: _notReadyMessage,
      );
    }

    try {
      final result = await _channel.invokeMethod<dynamic>('restartApp', args);

      if (result is Map) {
        return RestartResult.fromMap(result, fallbackMode: mode);
      }

      if (result == 'ok') {
        return RestartResult.ok(mode);
      }

      return RestartResult(
        success: false,
        mode: mode,
        code: 'UNKNOWN_RESULT',
        message: 'Unexpected restart result: $result',
      );
    } on PlatformException catch (error) {
      return RestartResult.error(error, mode);
    } on MissingPluginException catch (error) {
      return RestartResult(
        success: false,
        mode: mode,
        code: 'MISSING_PLUGIN',
        message: error.message ?? 'Restart plugin is not registered.',
      );
    }
  }

  static Map<String, dynamic> _restartArgs({
    required RestartMode mode,
    required String? webOrigin,
    required String? notificationTitle,
    required String? notificationBody,
    required bool forceKill,
  }) {
    return {
      'mode': mode.name,
      'webOrigin': webOrigin,
      'notificationTitle': notificationTitle,
      'notificationBody': notificationBody,
      'forceKill': forceKill,
      'structuredResult': true,
    };
  }
}

RestartMode _parseRestartMode(
  Object? value, {
  RestartMode fallback = RestartMode.platformDefault,
}) {
  if (value is String) {
    for (final mode in RestartMode.values) {
      if (mode.name == value) {
        return mode;
      }
    }
  }

  return fallback;
}
