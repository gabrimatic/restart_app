package gabrimatic.info.restart

import android.app.Activity
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import androidx.fragment.app.FragmentActivity
import androidx.fragment.app.FragmentManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.lang.ref.WeakReference

/** Android implementation for the `restart` platform channel. */
class RestartPlugin :
    FlutterPlugin,
    MethodCallHandler,
    ActivityAware {
    private lateinit var channel: MethodChannel

    // Identifies the engine that sent a request. An activity can show more than one.
    private var messenger: BinaryMessenger? = null
    private var activity: Activity? = null

    private class PendingRestart(
        activity: Activity,
        val forceKill: Boolean,
    ) {
        val originatingActivity = WeakReference(activity)
        var launchDispatched = false
    }

    private companion object {
        // Platform-channel handlers and ActivityAware callbacks run on the main looper.
        // This state is shared by every plugin instance, including other Flutter engines.
        var pendingRestart: PendingRestart? = null

        // Android can drop a launch without an error. No replacement attaches then, so
        // stop waiting after this long and accept another request.
        const val REPLACEMENT_TIMEOUT_MS = 10_000L

        const val KEPT_ENGINE_REASON =
            "The host app keeps its Flutter engine, so the default restart relaunches the activity " +
                "without starting Dart again. Use RestartMode.process to restart Dart."

        fun clearPendingRestart(request: PendingRestart) {
            if (pendingRestart === request) {
                pendingRestart = null
            }
        }

        fun activityManager(activity: Activity) = activity.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager

        /** Whether the user or the app pinned the screen. Kiosk apps allowed by a device owner can relaunch. */
        fun isScreenPinned(activity: Activity): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                activityManager(activity)?.lockTaskModeState == ActivityManager.LOCK_TASK_MODE_PINNED

        /** Whether [activity] is in a task that belongs to this app, not one that another app opened it in. */
        @Suppress("DEPRECATION")
        fun isInOwnTask(activity: Activity): Boolean =
            try {
                activityManager(activity)?.appTasks?.any { task ->
                    val info = task.taskInfo
                    val id = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) info.taskId else info.id
                    id == activity.taskId
                } ?: true
            } catch (e: RuntimeException) {
                // A task can disappear while it is being read.
                true
            }

        fun isVisible(activity: Activity): Boolean = activity.window?.decorView?.windowVisibility == View.VISIBLE

        /** Whether the engine outlives [activity], as with a cached engine or one the host provides. */
        fun keepsFlutterEngine(
            activity: Activity?,
            messenger: BinaryMessenger?,
        ): Boolean =
            try {
                when (activity) {
                    is FlutterActivity -> {
                        !activity.shouldDestroyEngineWithHost()
                    }

                    // FlutterFragmentActivity.shouldDestroyEngineWithHost() is false by default, even
                    // when the engine closes with the activity. Only the fragment has the answer.
                    is FragmentActivity -> {
                        val fragment = messenger?.let { findFlutterFragment(activity.supportFragmentManager, it) }
                        fragment != null && !fragment.shouldDestroyEngineWithHost()
                    }

                    else -> {
                        false
                    }
                }
            } catch (e: RuntimeException) {
                // A host can override these methods, and a fragment can close while it is being
                // read. The answer only explains the restart, so it must not stop one.
                false
            }

        /** Finds the fragment that shows the engine of [messenger], also inside other fragments. */
        fun findFlutterFragment(
            manager: FragmentManager,
            messenger: BinaryMessenger,
        ): FlutterFragment? =
            manager.fragments.filter { it.isAdded }.firstNotNullOfOrNull { fragment ->
                if (fragment is FlutterFragment && fragment.flutterEngine?.dartExecutor === messenger) {
                    fragment
                } else {
                    findFlutterFragment(fragment.childFragmentManager, messenger)
                }
            }
    }

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        messenger = flutterPluginBinding.binaryMessenger
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "restart")
        channel.setMethodCallHandler(this)
    }

    /**
     * Handles platform-channel calls from the Dart API.
     *
     * The result is sent before the restart is triggered so the Flutter engine has time to
     * deliver it across the platform channel. Without this delay, the task teardown can rip
     * down the engine mid-delivery, causing a FlutterJNI detached error.
     *
     * When forceKill is true, the longer delay lets the old engine deliver the response.
     * startActivity then requests the replacement launch and the current process exits
     * immediately, ensuring a cold restart with no stale native resources.
     */
    override fun onMethodCall(
        call: MethodCall,
        result: Result,
    ) {
        when (call.method) {
            "restartCapability" -> {
                result.success(
                    mapOf(
                        "fullProcessRestart" to true,
                        "flutterEngineRestart" to false,
                        "notificationFallback" to false,
                        "engineRestartConfigured" to false,
                        "platformDefaultMode" to "platformDefault",
                        "reason" to if (keepsFlutterEngine(activity, messenger)) KEPT_ENGINE_REASON else null,
                    ),
                )
            }

            "restartApp" -> {
                val mode = call.argument<String>("mode") ?: "platformDefault"
                val structuredResult = call.argument<Boolean>("structuredResult") ?: false
                if (mode != "platformDefault" && mode != "process") {
                    result.error(
                        "UNSUPPORTED_RESTART_MODE",
                        "Restart mode '$mode' is not supported on Android.",
                        null,
                    )
                    return
                }

                val forceKill = mode == "process" || (call.argument<Boolean>("forceKill") ?: false)
                val resolvedMode = if (forceKill) "process" else "platformDefault"
                if (pendingRestart != null) {
                    result.error(
                        "RESTART_ALREADY_IN_PROGRESS",
                        "A restart is already in progress.",
                        null,
                    )
                    return
                }
                val currentActivity = activity

                if (currentActivity == null) {
                    result.error("RESTART_FAILED", "No activity available", null)
                    return
                }

                if (isScreenPinned(currentActivity)) {
                    result.error(
                        "RESTART_FAILED",
                        "The app is pinned to the screen, and Android does not relaunch a pinned app. " +
                            "Unpin the app before restarting it.",
                        null,
                    )
                    return
                }

                if (!forceKill && keepsFlutterEngine(currentActivity, messenger)) {
                    Log.w("RestartPlugin", KEPT_ENGINE_REASON)
                }

                val request = PendingRestart(currentActivity, forceKill)
                pendingRestart = request

                val intent =
                    try {
                        val pm = currentActivity.packageManager
                        val pkg = currentActivity.packageName
                        // Android TV and Fire TV may expose only a leanback launcher.
                        val launcher =
                            pm.getLaunchIntentForPackage(pkg)
                                ?: if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                                    pm.getLeanbackLaunchIntentForPackage(pkg)
                                } else {
                                    null
                                }
                        launcher?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                    } catch (e: Exception) {
                        clearPendingRestart(request)
                        result.error("RESTART_FAILED", "Unable to find launch activity: ${e.message}", null)
                        return
                    }

                if (intent == null) {
                    clearPendingRestart(request)
                    result.error("RESTART_FAILED", "No launchable activity found", null)
                    return
                }

                // Delay the destructive operations so the platform channel result can be delivered
                // to the Dart side before the Flutter engine is torn down.
                val delay = if (forceKill) 300L else 100L
                val queued =
                    try {
                        Handler(Looper.getMainLooper()).postDelayed({
                            try {
                                // Keep the guard until a replacement activity attaches. Releasing
                                // here would let another engine restart during task teardown.
                                request.launchDispatched = true
                                // CLEAR_TASK finishes the previous activities of the app's own task.
                                // In another app's task it cannot, and Android would hand the launch
                                // to this activity instead of starting a new one. Out of sight, Android
                                // can also block the launch, so leave the activity open then.
                                if (!isInOwnTask(currentActivity) && isVisible(currentActivity)) {
                                    currentActivity.finish()
                                }
                                currentActivity.startActivity(intent)
                                if (forceKill) {
                                    Runtime.getRuntime().exit(0)
                                }
                                Handler(Looper.getMainLooper()).postDelayed({
                                    if (pendingRestart === request) {
                                        clearPendingRestart(request)
                                        Log.w("RestartPlugin", "No new Flutter activity attached after the restart request.")
                                    }
                                }, REPLACEMENT_TIMEOUT_MS)
                            } catch (e: Exception) {
                                clearPendingRestart(request)
                                Log.e("RestartPlugin", "Restart failed: ${e.message}", e)
                            }
                        }, delay)
                    } catch (e: Exception) {
                        clearPendingRestart(request)
                        result.error("RESTART_FAILED", "Unable to schedule restart: ${e.message}", null)
                        return
                    }

                if (!queued) {
                    clearPendingRestart(request)
                    result.error("RESTART_FAILED", "Unable to schedule restart", null)
                    return
                }

                if (structuredResult) {
                    result.success(
                        mapOf(
                            "success" to true,
                            "mode" to resolvedMode,
                        ),
                    )
                } else {
                    result.success("ok")
                }
            }

            else -> {
                result.notImplemented()
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        messenger = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        val pending = pendingRestart
        if (pending != null &&
            pending.launchDispatched &&
            !pending.forceKill &&
            pending.originatingActivity.get() !== binding.activity
        ) {
            clearPendingRestart(pending)
            // The launcher can live in a different task from the activity that asked for the
            // restart. Close that activity too, or the old app stays open next to the new one.
            pending.originatingActivity.get()?.let { original ->
                if (!original.isFinishing && !original.isDestroyed && original.taskId != binding.activity.taskId) {
                    original.finish()
                }
            }
        }
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activity = null
    }
}
