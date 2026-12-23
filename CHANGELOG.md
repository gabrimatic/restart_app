## 1.11.0

* macOS: a restart now asks the app to quit first, and opens it again after the old copy is gone. Before, the new copy opened first. It could miss data that the old copy saved while quitting, and a cancelled quit left two copies open.
* macOS: apps that allow only one running copy now restart. Before, they returned `RESTART_FAILED`.
* macOS: the app can still decline to quit, for example in `AppLifecycleListener.onExitRequested`. It then stays open, and you can request a restart again right away. If the app closes within 10 seconds, it opens again. After that, a quit does not reopen it.
* macOS: an app delegate that returns `.terminateLater` and replies from the main queue no longer freezes the app.
* macOS: an app on disk that can no longer start, for example after a failed update, now closes and does not come back. Before, the request returned `RESTART_FAILED`.
* Windows: the restarted app now opens in front. Before, it often opened behind other windows.
* Android: `Restart.restartCapability()` now also explains a kept Flutter engine in `reason` when the app uses `FlutterFragmentActivity` or `FlutterFragment`. The default restart logs a warning in these apps.
* iOS: added `viewControllerFactory` to `configureEngineRestart` and `setEngineFactory`, for apps that show their own `FlutterViewController` subclass. Before, a restart replaced it with a plain `FlutterViewController`.
* iOS: your launch screen now shows during a restart. Before, the screen was black until the first frame. With your own `viewControllerInstaller`, nothing changes.
* iOS: the restart notification now disappears when the user opens the app another way.
* Documented how to keep your own native channels after an iOS restart, what each platform does with launch arguments and links, and restarts in add-to-app, embedded web, and code push apps.
* The example now runs on macOS, Linux, and Windows.

## 1.10.3

* Windows: apps that allow only one running copy now restart. Before, the new copy started while the old one was still closing, so both quit.
* macOS: apps that allow only one running copy now stay open and return `RESTART_FAILED`. Before, the app quit and did not reopen. You can also restart again after the user cancels quitting and closes the extra copy.
* Android: a restart now works when another app opened yours in its own task. Before, nothing happened and later requests were rejected.
* Android: an app pinned to the screen now returns `RESTART_FAILED` and stays open. Before, the default restart did nothing and a process restart closed the app.
* Android: the old screen now closes when the restart opens in a different task. If Android ignores a launch, you can request a restart again after 10 seconds.
* Android: `Restart.restartCapability()` now explains in `reason` when the host app keeps its Flutter engine, as `audio_service` does. Use `RestartMode.process` to start Dart again in these apps.
* iOS: with several windows open, only the window that asked restarts. Before, a different window could restart and lose its state.
* iOS: a restart accepted just before the user leaves the app now runs when they return. Before, it was dropped.
* iOS: a native overlay window no longer blocks the restart, and an engine that the host app holds below a native screen is now closed.
* Web: `javascript:` URLs in `webOrigin` are now rejected. Before, they ran as a script.
* Calls made before Flutter is initialized, or from an isolate without a messenger, now return `NOT_INITIALIZED` instead of throwing.
* Documented every result code and how each platform handles these cases.
* Replaced Gradle syntax in the Android build file that Gradle 10 removes. The supported Android versions are unchanged.
* Removed the ignored `package` attribute from the Android manifest, which printed a warning on every build.
* Updated the agent skill example so it analyzes cleanly on current Flutter.
* Fixed the donation button image in the README.
* Updated the example to current dependencies and the Flutter 3.50 Android toolchain (AGP 9.3, Gradle 9.5, Kotlin 2.4).

## 1.10.2

* Fixed the agent skills install command to `dart run skills@ get -p restart_app`. The previous form ignored the package name and offered skills from every dependency.
* Reorganized the README around setup, error handling, and requirements.
* Removed an unused Gradle wrapper and Jetifier setting from the Android plugin project. App builds are unchanged.
* Updated the example to current dependencies and the Flutter 3.47 Android toolchain (AGP 9.1, Gradle 9.3, Kotlin 2.4). The example now requires Flutter 3.44 or later; the package requirements are unchanged.

## 1.10.1

* Simplified the README, guides, examples, and changelog; corrected documentation links.
* Clarified web routes, iOS setup, restart results, and Android requirements.
* Improved package descriptions and AI agent guidance, with a new documentation index.

## 1.10.0

* Fixed web restarts for identical URLs and fragment changes, including fragment removal.
* Preserved browser history replacement and HTML base URL resolution for restart destinations.
* Fixed documentation theme icons and resource loading in the static site.
* Improved the example's saved-data checks and restart testing across all six platforms.

## 1.9.2

* Added bundled AI agent skills for restart integration and iOS engine setup.
* Return `MISSING_PLUGIN` when native registration is missing, and handle invalid capability responses.
* Reject overlapping restart requests and allow retry after a failed restart.
* Fixed iOS custom-window selection, engine reconfiguration, and notification handling across engine registrations.
* Keep Linux running if relaunch fails; clean up failed Windows launches and report macOS launch failures.
* Updated the example for UIScene and expanded compatibility checks for Flutter, CocoaPods, SwiftPM, and AGP 9.

## 1.9.1

* Fixed AGP 9 builds failing with `Could not find method kotlin()`, including Flutter 3.44 projects ([#56](https://github.com/gabrimatic/restart_app/issues/56)).
* Support Kotlin configuration with AGP 9's built-in Kotlin either enabled or disabled.

## 1.9.0

**Upgrade notes:** Android now requires API 21, Java 17, AGP 8.1.4, and Kotlin 2.0.21. The iOS CocoaPods minimum is now iOS 12. Update older build configurations before upgrading.

**Web behavior change:** a restart now keeps the browser URL instead of opening the website root. Pass `webOrigin: '/'` to restart at the website root.

* Fixed Windows relaunch failures returning success.
* Preserved the requested mode when a platform returns an unknown mode, and handled malformed result fields.
* Fixed duplicate Android activity termination and prepared Kotlin setup for AGP 9.
* Aligned the iOS minimum across CocoaPods and SwiftPM, and moved macOS AppKit calls to the main thread.
* Added restart-mode examples and browser and desktop restart tests.

## 1.8.3

* **API change:** removed `Restart.restart()`. Use `Restart.restartApp()`, which now returns `Future<RestartResult>` instead of `Future<bool>`.
* Kept all options on that method: `mode`, `webOrigin`, `forceKill`, `notificationTitle`, and `notificationBody`.
* Simplified the example and setup documentation.

## 1.8.2

* Return a failed result when iOS engine restart is not configured, instead of falling back to notifications.
* Removed `iosLegacyNotificationFallback`; use `RestartMode.notificationFallback` to request notification relaunch.
* Added example checks for plugins after a restart.

## 1.8.1

* Reject unsupported modes and return the resolved mode on supported platforms.
* Made Android `RestartMode.process` use the force-kill path.
* Run the iOS `beforeRestart` hook before creating the replacement engine.
* Updated the example's Android build tools.

## 1.8.0

* Added `RestartResult`, `RestartMode`, and `Restart.restartCapability()`.
* Added iOS Flutter engine restart with native configuration, plugin registration, and old-engine cleanup.
* Kept notification relaunch as an explicit fallback. Automatic full process restart remains unsupported on iOS.

## 1.7.3

* Fixed the SwiftPM target path causing Xcode build failures ([#52](https://github.com/gabrimatic/restart_app/issues/52)).

## 1.7.2

* Fixed SwiftPM file locations for iOS and macOS.

## 1.7.1

* Added Swift Package Manager support for iOS and macOS.

## 1.7.0

* Added Linux and Windows support.
* Added Android TV and Fire TV support.
* Changed native failures to return `false` instead of throwing `PlatformException`.
* Added automated checks and unit tests.

## 1.6.0

* Added native macOS app relaunch support.

## 1.5.2

* Fixed Android FlutterJNI errors by delivering the result before tearing down the engine.
* Lowered the Dart minimum to 3.4.0 (Flutter 3.22 or later).
* Corrected iOS setup instructions and documented background-isolate use.

## 1.5.1

* Added Android `forceKill` and fixed iOS notification relaunch.
* **Breaking change on iOS:** denied notification permission now throws `PlatformException` with code `NOTIFICATION_DENIED`.
* Removed the unused `plugin_platform_interface` dependency and corrected package metadata and examples.

## 1.3.3

* Fixed web argument parsing crashes ([#35](https://github.com/gabrimatic/restart_app/issues/35), [#51](https://github.com/gabrimatic/restart_app/issues/51)) and hash routing ([#14](https://github.com/gabrimatic/restart_app/issues/14)).
* Fixed Android crashes when no launch intent is available ([#50](https://github.com/gabrimatic/restart_app/issues/50)).
* Fixed iOS `restartApp()` always returning `false` ([#48](https://github.com/gabrimatic/restart_app/issues/48)).

## 1.3.2

* Updated to the stable `web` package.

## 1.3.1

* Updated JVM, Kotlin, and web dependencies; resolved Firebase dependency conflicts.

## 1.3.0

* Added custom iOS notification titles and messages.
* Added web WebAssembly support.
* Updated Android namespace, Kotlin, and activity handling.

## 1.2.1

* Added API documentation.

## 1.2.0

* Added iOS support.

## 1.1.3

* Updated to Flutter 3.10 and refreshed the example.

## 1.1.2

* Updated to Flutter 3.7.

## 1.1.1+1

* Documented iOS support.

## 1.1.1

* Updated Gradle.

## 1.1.0+1

* Updated to Flutter 3.0.

## 1.1.0

* Added web support.

## 1.0.3

* Updated the README version.

## 1.0.2

* Updated the package name in examples.

## 1.0.1

* Updated the package name.

## 1.0.0

* Added null safety.
