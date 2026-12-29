package io.nebula.vpn_service

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

// kav2：安卓 channel 真实现。之前所有方法 notImplemented，Dart 侧
// start() 在非 Windows 直接假装成功。现在：prepareConfig 存配置路径，
// start 先走 VpnService.prepare 权限弹窗，再拉起 VpnServiceImpl 前台服务
// 跑 libbox 核心，等状态变 connected 才回 Dart（失败带真实原因）。
class VpnServicePlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    companion object {
        const val PREFS_NAME = "kav2_vpn_service"
        private const val REQUEST_VPN_PERMISSION = 10086
    }

    private var context: Context? = null
    private var activity: Activity? = null
    private var channel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var pendingStartResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "io.nebula.vpn_service")
        channel?.setMethodCallHandler(this)
        eventChannel = EventChannel(binding.binaryMessenger, "io.nebula.vpn_service/state")
        eventChannel?.setStreamHandler(this)
        VpnServiceImpl.stateListener = { state, error ->
            mainHandler.post {
                val name = if (state == VpnState.DISCONNECTED &&
                    VpnServiceImpl.userStopRequested
                ) {
                    VpnServiceImpl.userStopRequested = false
                    "disconnected:user_stop"
                } else {
                    stateName(state)
                }
                eventSink?.success(name)
                val pending = pendingStartResult
                if (pending != null) {
                    when (state) {
                        VpnState.CONNECTED -> {
                            pendingStartResult = null
                            pending.success(null)
                        }
                        VpnState.DISCONNECTED -> {
                            pendingStartResult = null
                            pending.success(error ?: VpnServiceImpl.lastError ?: "start failed")
                        }
                        else -> {
                        }
                    }
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        eventChannel?.setStreamHandler(null)
        eventChannel = null
        VpnServiceImpl.stateListener = null
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_VPN_PERMISSION) {
            return false
        }
        val pending = pendingStartResult
        if (resultCode == Activity.RESULT_OK) {
            startService()
        } else if (pending != null) {
            pendingStartResult = null
            pending.success("vpn permission denied")
        }
        return true
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        events?.success(stateName(VpnServiceImpl.getCurrentState()))
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun stateName(state: VpnState): String {
        return when (state) {
            VpnState.CONNECTED -> "connected"
            VpnState.CONNECTING -> "connecting"
            VpnState.DISCONNECTING -> "disconnecting"
            else -> "disconnected"
        }
    }

    private fun startService() {
        val ctx = context ?: return
        val intent = Intent(ctx, VpnServiceImpl::class.java)
            .setAction(VpnServiceImpl.ACTION_START)
        ContextCompat.startForegroundService(ctx, intent)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val ctx = context
        if (ctx == null) {
            result.error("no_context", "plugin not attached", null)
            return
        }
        when (call.method) {
            "prepareConfig" -> {
                val args = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                val editor = ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                for ((key, value) in args) {
                    when (value) {
                        is String -> editor.putString(key.toString(), value)
                        is Number -> editor.putLong(key.toString(), value.toLong())
                        is Boolean -> editor.putBoolean(key.toString(), value)
                    }
                }
                editor.apply()
                result.success(null)
            }
            "start" -> {
                if (VpnServiceImpl.getCurrentState() == VpnState.CONNECTED) {
                    // 已连接：重载新配置。等重载结果再回 Dart，不能先报
                    // 成功、重载失败（如端口占用）却没人知道。
                    pendingStartResult = result
                    startService()
                    return
                }
                pendingStartResult = result
                val prepareIntent = VpnService.prepare(ctx)
                if (prepareIntent != null) {
                    val act = activity
                    if (act == null) {
                        pendingStartResult = null
                        result.success("vpn permission activity not available")
                        return
                    }
                    act.startActivityForResult(prepareIntent, REQUEST_VPN_PERMISSION)
                } else {
                    startService()
                }
            }
            "stop" -> {
                val intent = Intent(ctx, VpnServiceImpl::class.java)
                    .setAction(VpnServiceImpl.ACTION_STOP)
                try {
                    ctx.startService(intent)
                } catch (_: Exception) {
                    // 服务没在跑时 startService 可能被后台限制，忽略。
                }
                result.success(null)
            }
            "state" -> {
                result.success(stateName(VpnServiceImpl.getCurrentState()))
            }
            "nativeLibraryDir" -> {
                // kav2 (aa 2026-12-29): Android tsubasa core ships
                // as libyamabiko.so in jniLibs and is exec'd from
                // here (extractNativeLibs=true).
                result.success(ctx.applicationInfo.nativeLibraryDir)
            }
            "getSystemVersion" -> {
                result.success(Build.VERSION.SDK_INT.toString())
            }
            "getABIs" -> {
                result.success(Build.SUPPORTED_ABIS.joinToString(",", "[", "]"))
            }
            else -> result.notImplemented()
        }
    }
}
