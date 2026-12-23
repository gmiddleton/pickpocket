package org.pickpocket.pickpocket

import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Besides hosting Flutter, this joins the Pocket's own Wi-Fi network for the
 * fast transfer. Android asks the user to approve the network, connects to it
 * alongside the normal Wi-Fi where the phone supports that, and never routes
 * anything but this app's traffic through it.
 */
class MainActivity : FlutterActivity() {
    private var callback: ConnectivityManager.NetworkCallback? = null
    private var askedForNotifications = false

    /** What a tap on the home-screen widget asked for, until Flutter takes it. */
    private var widgetAction: String? = null
    private var widgetChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Not when Android rebuilds the app from the recent apps list: that
        // delivers the old tap again.
        val replayed = savedInstanceState != null ||
            (intent?.flags ?: 0) and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!replayed) widgetAction = widgetActionOf(intent)
        super.onCreate(savedInstanceState)
    }

    /** A widget tap while the app is already open. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val action = widgetActionOf(intent) ?: return
        widgetChannel?.invokeMethod("action", action)
    }

    private fun widgetActionOf(intent: Intent?): String? = when (intent?.action) {
        RecordWidget.ACTION_RECORD -> "record"
        RecordWidget.ACTION_STOP -> "stop"
        else -> null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        widgetChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pickpocket/widget")
            .also {
                it.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "take" -> {
                            result.success(widgetAction)
                            widgetAction = null
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pickpocket/work")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "set" -> {
                        val on = call.argument<Boolean>("on") ?: false
                        if (on) askForNotifications()
                        WorkService.set(applicationContext, on, call.argument<String>("text"))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pickpocket/wifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                    "join" -> {
                        val ssid = call.argument<String>("ssid")
                        val password = call.argument<String>("password")
                        val timeoutMs = call.argument<Int>("timeoutMs") ?: 75000
                        if (ssid == null || password == null ||
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q
                        ) {
                            result.success(false)
                        } else {
                            join(ssid, password, timeoutMs, result)
                        }
                    }
                    "unmetered" -> result.success(unmetered())
                    "leave" -> {
                        leave()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Android 13 and newer show the "working" notification only if the user
     * allows notifications. Asked once, the first time there is work; the
     * work is protected either way.
     */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || askedForNotifications) return
        askedForNotifications = true
        val permission = android.Manifest.permission.POST_NOTIFICATIONS
        if (checkSelfPermission(permission) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(permission), 7)
        }
    }

    private fun connectivity(): ConnectivityManager =
        getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager

    /** Whether the connection in use has no data allowance (Wi-Fi, usually). */
    private fun unmetered(): Boolean {
        val manager = connectivity()
        val network = manager.activeNetwork ?: return false
        val capabilities = manager.getNetworkCapabilities(network) ?: return false
        return capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun join(ssid: String, password: String, timeoutMs: Int, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(false)
            return
        }
        leave()
        val manager = connectivity()
        val specifier = WifiNetworkSpecifier.Builder()
            .setSsid(ssid)
            .setWpa2Passphrase(password)
            .setIsHiddenSsid(true) // the Pocket does not broadcast its name
            .build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()
        var answered = false
        val mine = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                // Send this app's sockets over the Pocket's network.
                val bound = manager.bindProcessToNetwork(network)
                if (!answered) {
                    answered = true
                    result.success(bound)
                }
            }

            override fun onUnavailable() {
                if (!answered) {
                    answered = true
                    result.success(false)
                }
                if (callback === this) leave()
            }

            override fun onLost(network: Network) {
                manager.bindProcessToNetwork(null)
            }
        }
        callback = mine
        try {
            manager.requestNetwork(request, mine, Handler(Looper.getMainLooper()), timeoutMs)
        } catch (e: Exception) {
            callback = null
            if (!answered) {
                answered = true
                result.success(false)
            }
        }
    }

    /** Lets go of the Pocket's network; the phone returns to its usual one. */
    private fun leave() {
        val manager = connectivity()
        manager.bindProcessToNetwork(null)
        val mine = callback ?: return
        callback = null
        try {
            manager.unregisterNetworkCallback(mine)
        } catch (e: Exception) {
            // Already released.
        }
    }

    override fun onDestroy() {
        leave()
        // If the app is closed for good, nothing is left to protect.
        if (isFinishing) WorkService.set(applicationContext, false, null)
        super.onDestroy()
    }
}
