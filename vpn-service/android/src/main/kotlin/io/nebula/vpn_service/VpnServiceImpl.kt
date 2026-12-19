package io.nebula.vpn_service

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.ProxyInfo
import android.net.VpnService
import android.os.Build
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.Process
import android.system.OsConstants
import android.util.Log
import io.nekohasekai.libbox.BridgeOptions
import io.nekohasekai.libbox.BridgeSession
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NeighborUpdateListener
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.PlatformUser
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.ShellSession
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.SystemProxyStatus
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import java.io.File
import java.net.Inet6Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import io.nekohasekai.libbox.NetworkInterface as LibboxNetworkInterface
import io.nekohasekai.libbox.Notification as LibboxNotification

// karing-v2：安卓真核心。之前这里是空壳（onBind 返回 null、无 TUN、无核心），
// 安卓版只能打开界面、连不上节点。现在用官方 sing-box libbox（CI 现编
// libbox.aar，见 build.yml）跑核心：读 Dart 侧生成的 service_core.json，
// CommandServer.startOrReloadService 启动，openTun 用 VpnService.Builder
// 建 TUN，autoDetectInterfaceControl 用 protect(fd) 防回环。
// 配置路径等由 Dart prepareConfig 经 channel 存进 SharedPreferences。
class VpnServiceImpl : VpnService(), PlatformInterface, CommandServerHandler {

    companion object {
        const val ACTION_START = "io.nebula.vpn_service.ACTION_START"
        const val ACTION_STOP = "io.nebula.vpn_service.ACTION_STOP"
        const val ACTION_START_RESULT = "io.nebula.vpn_service.ACTION_START_RESULT"
        // NOTE: intentionally spelled STOPED (not STOPPED) to match the call sites.
        const val ACTION_STOPED = "io.nebula.vpn_service.ACTION_STOPED"
        const val ACTION_STATE = "io.nebula.vpn_service.ACTION_STATE"

        const val service_file_name = "vpn_service.json"

        private const val TAG = "Kav2VpnService"
        private const val CHANNEL_ID = "kav2_vpn"
        private const val NOTIFICATION_ID = 1001

        @Volatile
        var stateValue: VpnState = VpnState.DISCONNECTED
            private set

        // karing-v2: notification ACTION_STOP / onRevoke is a manual
        // stop; mark it so Dart keepalive does not resurrect the VPN.
        @Volatile var userStopRequested: Boolean = false

        @Volatile
        var lastError: String? = null
            private set

        // VpnServicePlugin 注册的状态监听（同进程）。
        @Volatile
        var stateListener: ((VpnState, String?) -> Unit)? = null

        @JvmStatic
        fun getCurrentState(): VpnState = stateValue

        // karing-v2: core state must be static: Android may create a new
        // service instance while the old one is still stopping, and two
        // cores fight over the cache-file lock (timeout).
        val coreLock = Any()
        var sharedCommandServer: CommandServer? = null
        var sharedTunFd: ParcelFileDescriptor? = null

        internal fun setState(state: VpnState, error: String? = null) {
            stateValue = state
            if (error != null) {
                lastError = error
            }
            if (state == VpnState.CONNECTED) {
                lastError = null
            }
            try {
                stateListener?.invoke(state, error)
            } catch (e: Exception) {
                Log.e(TAG, "stateListener failed", e)
            }
        }
    }

    private var commandServer: CommandServer?
        get() = sharedCommandServer
        set(value) { sharedCommandServer = value }
    private var tunFd: ParcelFileDescriptor?
        get() = sharedTunFd
        set(value) { sharedTunFd = value }
    private var interfaceListener: InterfaceUpdateListener? = null
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var systemProxyAvailable = false
    private var systemProxyEnabled = false

    override fun onBind(intent: Intent?): IBinder? {
        // 系统绑 VPN 服务时走父类；其它绑定不提供。
        return super.onBind(intent)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                userStopRequested = true
                Thread { stopCore() }.start()
            }
            else -> {
                userStopRequested = false
                startForegroundWithNotification()
                Thread { startCore() }.start()
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        userStopRequested = true
        Thread { stopCore() }.start()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopCore()
        super.onDestroy()
    }

    private fun prefs() = getSharedPreferences(VpnServicePlugin.PREFS_NAME, Context.MODE_PRIVATE)

    private fun startCore() = synchronized(coreLock) { startCoreLocked() }

    private fun startCoreLocked() {
        if (stateValue == VpnState.CONNECTED || stateValue == VpnState.CONNECTING) {
            // 已在跑：重载新配置（Dart restart 走 stop+start，这里兜底）。
            reloadCore()
            return
        }
        setState(VpnState.CONNECTING)
        try {
            val p = prefs()
            val baseDir = p.getString("base_dir", "") ?: ""
            val corePath = p.getString("core_path", "") ?: ""
            if (baseDir.isEmpty() || corePath.isEmpty()) {
                throw IllegalStateException("core config not prepared")
            }
            val configFile = File(corePath)
            if (!configFile.exists()) {
                throw IllegalStateException("service core config not found: $corePath")
            }
            // 规则集在配置里是相对路径 flutter_assets/assets/datas/...，
            // 安卓上资产在 APK 里，先解到数据目录，核心按 workingPath 找。
            extractAssetsIfNeeded(File(baseDir))

            val options = SetupOptions()
            options.basePath = baseDir
            options.workingPath = baseDir
            options.tempPath = cacheDir.absolutePath
            options.fixAndroidStack = true
            options.logMaxLines = 3000
            options.crashReportSource = "kav2"
            options.appVersion = p.getString("version", "") ?: ""
            options.appMarketingVersion = p.getString("version", "") ?: ""
            Libbox.setup(options)

            // karing-v2: close any previous core first, otherwise its
            // cache-file (bbolt) lock makes the new start time out.
            try { commandServer?.closeService() } catch (_: Exception) {}
            try { commandServer?.close() } catch (_: Exception) {}
            commandServer = null
            val server = CommandServer(this, this)
            server.start()
            commandServer = server
            val content = configFile.readText()
            server.startOrReloadService(content, OverrideOptions())
            setState(VpnState.CONNECTED)
            sendBroadcast(Intent(ACTION_START_RESULT).setPackage(packageName))
            sendBroadcast(Intent(ACTION_STATE).setPackage(packageName))
            Log.i(TAG, "core started, libbox ${Libbox.version()}")
        } catch (e: Exception) {
            Log.e(TAG, "start core failed", e)
            writeErrorFile(e.message ?: e.toString())
            // A half-started core may already hold inbound ports; close
            // it now or the next start fails address already in use.
            closeCoreLocked()
            setState(VpnState.DISCONNECTED, e.message ?: e.toString())
            sendBroadcast(Intent(ACTION_START_RESULT).setPackage(packageName))
            stopSelf()
        }
    }

    private fun reloadCore() = synchronized(coreLock) { reloadCoreLocked() }

    private fun reloadCoreLocked() {
        try {
            val corePath = prefs().getString("core_path", "") ?: ""
            val content = File(corePath).readText()
            commandServer?.startOrReloadService(content, OverrideOptions())
            setState(VpnState.CONNECTED)
        } catch (e: Exception) {
            Log.e(TAG, "reload core failed", e)
            writeErrorFile(e.message ?: e.toString())
            closeCoreLocked()
            setState(VpnState.DISCONNECTED, e.message ?: e.toString())
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    private fun stopCore() = synchronized(coreLock) { stopCoreLocked() }

    private fun closeCoreLocked() {
        try {
            tunFd?.close()
        } catch (_: Exception) {
        }
        tunFd = null
        try {
            commandServer?.closeService()
        } catch (e: Exception) {
            Log.e(TAG, "closeService failed", e)
        }
        try {
            commandServer?.close()
        } catch (e: Exception) {
            Log.e(TAG, "commandServer close failed", e)
        }
        commandServer = null
    }

    private fun stopCoreLocked() {
        closeCoreLocked()
        setState(VpnState.DISCONNECTED)
        sendBroadcast(Intent(ACTION_STOPED).setPackage(packageName))
        sendBroadcast(Intent(ACTION_STATE).setPackage(packageName))
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun writeErrorFile(message: String) {
        try {
            val errPath = prefs().getString("err_path", "") ?: ""
            if (errPath.isNotEmpty()) {
                File(errPath).writeText(message)
            }
        } catch (_: Exception) {
        }
    }

    private fun extractAssetsIfNeeded(baseDir: File) {
        val marker = File(baseDir, "flutter_assets/assets/datas/.extracted")
        val info = packageManager.getPackageInfo(packageName, 0)
        val version = "${info.longVersionCode}-${info.lastUpdateTime}"
        if (marker.exists() && marker.readText() == version) {
            return
        }
        File(baseDir, "flutter_assets/assets/datas").deleteRecursively()
        copyAssetDir("flutter_assets/assets/datas", File(baseDir, "flutter_assets/assets/datas"))
        marker.parentFile?.mkdirs()
        marker.writeText(version)
    }

    private fun copyAssetDir(assetPath: String, target: File) {
        val children = assets.list(assetPath) ?: return
        if (children.isEmpty()) {
            // 文件
            target.parentFile?.mkdirs()
            assets.open(assetPath).use { input ->
                target.outputStream().use { output -> input.copyTo(output) }
            }
            return
        }
        target.mkdirs()
        for (child in children) {
            copyAssetDir("$assetPath/$child", File(target, child))
        }
    }

    private fun startForegroundWithNotification() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "KA-V2 VPN", NotificationManager.IMPORTANCE_LOW),
            )
        }
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pending = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setContentTitle("KA-V2")
            .setContentText("VPN 已连接")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentIntent(pending)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SYSTEM_EXEMPTED,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    // ---- CommandServerHandler ----

    override fun serviceStop() {
        Thread { stopCore() }.start()
    }

    override fun serviceReload() {
        reloadCore()
    }

    override fun getSystemProxyStatus(): SystemProxyStatus {
        val status = SystemProxyStatus()
        status.available = systemProxyAvailable
        status.enabled = systemProxyEnabled
        return status
    }

    override fun setSystemProxyEnabled(isEnabled: Boolean) {
        systemProxyEnabled = isEnabled
        reloadCore()
    }

    override fun triggerNativeCrash() {
        Thread {
            Thread.sleep(200)
            throw RuntimeException("debug native crash")
        }.start()
    }

    override fun writeDebugMessage(message: String?) {
        Log.d(TAG, message ?: "")
    }

    override fun connectSSHAgent(): Int = -1

    // ---- PlatformInterface ----

    override fun localDNSTransport(): LocalDNSTransport? = null

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        protect(fd)
    }

    override fun openTun(options: TunOptions): Int {
        if (prepare(this) != null) {
            throw IllegalStateException("android: missing vpn permission")
        }
        val builder = Builder()
            .setSession("KA-V2")
            .setMtu(options.mtu)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }
        // karing-v2: no allowBypass (v2rayNG never calls it, karing
        // defaults off); apps must not escape the VPN (2026-12-16).

        val inet4Address = options.inet4Address
        while (inet4Address.hasNext()) {
            val address = inet4Address.next()
            builder.addAddress(address.address(), address.prefix())
        }
        val inet6Address = options.inet6Address
        var hasInet6Address = false
        while (inet6Address.hasNext()) {
            val address = inet6Address.next()
            builder.addAddress(address.address(), address.prefix())
            hasInet6Address = true
        }

        if (!options.autoRoute) {
            // karing-v2: proxy-only VPN still becomes the default
            // network; without DNS servers apps that resolve via
            // system DNS hang while browsers (proxy resolves) work
            // (aa 2026-12-16: domestic web ok, Toutiao/Doubao dead).
            try {
                builder.addDnsServer("223.5.5.5")
                builder.addDnsServer("119.29.29.29")
                builder.addDnsServer("223.6.6.6")
                builder.addDnsServer("119.28.28.28")
            } catch (_: Exception) {
            }
        }
        if (options.autoRoute) {
            if (options.dnsMode.value != Libbox.DNSModeDisabled) {
                val dnsServerAddress = options.dnsServerAddress
                while (dnsServerAddress.hasNext()) {
                    builder.addDnsServer(dnsServerAddress.next())
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val inet4RouteAddress = options.inet4RouteAddress
                var hasInet4Route = false
                while (inet4RouteAddress.hasNext()) {
                    val route = inet4RouteAddress.next()
                    builder.addRoute(route.address(), route.prefix())
                    hasInet4Route = true
                }
                if (!hasInet4Route && options.inet4Address.hasNext()) {
                    builder.addRoute("0.0.0.0", 0)
                }
                val inet6RouteAddress = options.inet6RouteAddress
                var hasInet6Route = false
                while (inet6RouteAddress.hasNext()) {
                    val route = inet6RouteAddress.next()
                    builder.addRoute(route.address(), route.prefix())
                    hasInet6Route = true
                }
                if (!hasInet6Route && hasInet6Address) {
                    builder.addRoute("::", 0)
                }
                val inet4Exclude = options.inet4RouteExcludeAddress
                while (inet4Exclude.hasNext()) {
                    val route = inet4Exclude.next()
                    builder.excludeRoute(
                        android.net.IpPrefix(
                            java.net.InetAddress.getByName(route.address()),
                            route.prefix(),
                        ),
                    )
                }
                val inet6Exclude = options.inet6RouteExcludeAddress
                while (inet6Exclude.hasNext()) {
                    val route = inet6Exclude.next()
                    builder.excludeRoute(
                        android.net.IpPrefix(
                            java.net.InetAddress.getByName(route.address()),
                            route.prefix(),
                        ),
                    )
                }
            } else {
                val inet4RouteRange = options.inet4RouteRange
                while (inet4RouteRange.hasNext()) {
                    val route = inet4RouteRange.next()
                    builder.addRoute(route.address(), route.prefix())
                }
                val inet6RouteRange = options.inet6RouteRange
                while (inet6RouteRange.hasNext()) {
                    val route = inet6RouteRange.next()
                    builder.addRoute(route.address(), route.prefix())
                }
            }

            val includePackage = options.includePackage
            while (includePackage.hasNext()) {
                try {
                    builder.addAllowedApplication(includePackage.next())
                } catch (e: PackageManager.NameNotFoundException) {
                    Log.e(TAG, "addAllowedApplication failed", e)
                }
            }
            val excludePackage = options.excludePackage
            while (excludePackage.hasNext()) {
                try {
                    builder.addDisallowedApplication(excludePackage.next())
                } catch (e: PackageManager.NameNotFoundException) {
                    Log.e(TAG, "addDisallowedApplication failed", e)
                }
            }
        }

        if (options.isHTTPProxyEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            systemProxyAvailable = true
            systemProxyEnabled = true
            builder.setHttpProxy(
                ProxyInfo.buildDirectProxy(
                    options.httpProxyServer,
                    options.httpProxyServerPort,
                    options.httpProxyBypassDomain.toList(),
                ),
            )
        } else {
            systemProxyAvailable = false
            systemProxyEnabled = false
        }

        val pfd = builder.establish()
            ?: throw IllegalStateException("android: the application is not prepared or is revoked")
        tunFd = pfd
        return pfd.fd
    }

    override fun useProcFS(): Boolean = false

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String,
        sourcePort: Int,
        destinationAddress: String,
        destinationPort: Int,
    ): ConnectionOwner {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw IllegalStateException("android: connection owner not supported")
        }
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val uid = connectivity.getConnectionOwnerUid(
            ipProtocol,
            InetSocketAddress(sourceAddress, sourcePort),
            InetSocketAddress(destinationAddress, destinationPort),
        )
        if (uid == Process.INVALID_UID) {
            throw IllegalStateException("android: connection owner not found")
        }
        val owner = ConnectionOwner()
        owner.userId = uid
        val packages = packageManager.getPackagesForUid(uid)?.toList() ?: emptyList()
        owner.userName = packages.firstOrNull() ?: ""
        owner.setAndroidPackageNames(StringArray(packages.iterator()))
        return owner
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        interfaceListener = listener
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                updateDefaultInterface(connectivity, network)
            }

            override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                updateDefaultInterface(connectivity, network)
            }

            override fun onLost(network: Network) {
                // karing-v2 第三批：旧网丢失时回落到其它非 VPN 网络，
                // 不能把已消失的网卡留给核心（切网断流）。没有可用网
                // 时清掉 underlying，等 onAvailable 再设。
                val fallback = connectivity.allNetworks.firstOrNull { candidate ->
                    candidate != network &&
                        connectivity.getNetworkCapabilities(candidate)
                            ?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) != true &&
                        connectivity.getNetworkCapabilities(candidate)
                            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
                }
                if (fallback != null) {
                    updateDefaultInterface(connectivity, fallback)
                } else {
                    try {
                        setUnderlyingNetworks(null)
                    } catch (_: Exception) {
                    }
                }
            }
        }
        networkCallback = callback
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        connectivity.registerNetworkCallback(request, callback)
        connectivity.activeNetwork?.let { updateDefaultInterface(connectivity, it) }
    }

    private fun updateDefaultInterface(connectivity: ConnectivityManager, network: Network) {
        val listener = interfaceListener ?: return
        // karing-v2: never report our own VPN network as the default
        // interface. activeNetwork is the VPN once it is up; binding
        // direct outbound to tun blackholes domestic direct traffic
        // (aa 2026-12-16: domestic apps hang in split mode).
        val caps = connectivity.getNetworkCapabilities(network)
        if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) {
            return
        }
        val linkProperties = connectivity.getLinkProperties(network) ?: return
        val name = linkProperties.interfaceName ?: return
        val index = try {
            NetworkInterface.getByName(name)?.index ?: 0
        } catch (_: Exception) {
            0
        }
        val capabilities = connectivity.getNetworkCapabilities(network)
        val metered = capabilities?.hasCapability(
            NetworkCapabilities.NET_CAPABILITY_NOT_METERED,
        ) != true
        // karing-v2 第三批：告诉系统 VPN 底层走这张网，切网时系统
        // 才能正确迁移、直连不被旧网卡黑洞。
        try {
            setUnderlyingNetworks(arrayOf(network))
        } catch (_: Exception) {
        }
        try {
            listener.updateDefaultInterface(name, index, metered, false)
        } catch (e: Exception) {
            Log.e(TAG, "updateDefaultInterface failed", e)
        }
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
        interfaceListener = null
        val callback = networkCallback
        if (callback != null) {
            try {
                getSystemService(ConnectivityManager::class.java)
                    .unregisterNetworkCallback(callback)
            } catch (_: Exception) {
            }
            networkCallback = null
        }
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val networkInterfaces = NetworkInterface.getNetworkInterfaces().toList()
        val interfaces = mutableListOf<LibboxNetworkInterface>()
        for (network in connectivity.allNetworks) {
            val linkProperties = connectivity.getLinkProperties(network) ?: continue
            val capabilities = connectivity.getNetworkCapabilities(network) ?: continue
            val name = linkProperties.interfaceName ?: continue
            val networkInterface = networkInterfaces.find { it.name == name } ?: continue
            val boxInterface = LibboxNetworkInterface()
            boxInterface.name = name
            boxInterface.index = networkInterface.index
            try {
                boxInterface.mtu = networkInterface.mtu
            } catch (_: Exception) {
            }
            boxInterface.dnsServer = StringArray(
                linkProperties.dnsServers.mapNotNull { it.hostAddress }.iterator(),
            )
            boxInterface.gateway = StringArray(
                linkProperties.routes
                    .filter { it.destination.prefixLength == 0 }
                    .mapNotNull { it.gateway }
                    .filterNot { it.isAnyLocalAddress }
                    .mapNotNull { it.hostAddress }
                    .iterator(),
            )
            boxInterface.type = when {
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ->
                    Libbox.InterfaceTypeWIFI
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) ->
                    Libbox.InterfaceTypeCellular
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) ->
                    Libbox.InterfaceTypeEthernet
                else -> Libbox.InterfaceTypeOther
            }
            boxInterface.addresses = StringArray(
                networkInterface.interfaceAddresses.map { address ->
                    val host = if (address.address is Inet6Address) {
                        Inet6Address.getByAddress(address.address.address).hostAddress
                    } else {
                        address.address.hostAddress
                    }
                    "$host/${address.networkPrefixLength}"
                }.iterator(),
            )
            var flags = 0
            if (capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                flags = flags or OsConstants.IFF_UP or OsConstants.IFF_RUNNING
            }
            if (networkInterface.isLoopback) {
                flags = flags or OsConstants.IFF_LOOPBACK
            }
            if (networkInterface.isPointToPoint) {
                flags = flags or OsConstants.IFF_POINTOPOINT
            }
            if (networkInterface.supportsMulticast()) {
                flags = flags or OsConstants.IFF_MULTICAST
            }
            boxInterface.flags = flags
            boxInterface.metered =
                !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            interfaces.add(boxInterface)
        }
        return InterfaceArray(interfaces.iterator())
    }

    override fun underNetworkExtension(): Boolean = false

    override fun includeAllNetworks(): Boolean = false

    override fun readWIFIState(): WIFIState? = null

    override fun clearDNSCache() {
    }

    override fun sendNotification(notification: LibboxNotification) {
        val manager = getSystemService(NotificationManager::class.java)
        val channel = "notification-${notification.typeID}"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    channel,
                    notification.typeName,
                    NotificationManager.IMPORTANCE_HIGH,
                ),
            )
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val built = builder
            .setContentTitle(notification.title)
            .setContentText(notification.body)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setAutoCancel(true)
            .build()
        manager.notify(notification.identifier, notification.typeID, built)
    }

    override fun cancelNotification(identifier: String, typeID: Int) {
        getSystemService(NotificationManager::class.java).cancel(identifier, typeID)
    }

    override fun startNeighborMonitor(listener: NeighborUpdateListener?) {
    }

    override fun closeNeighborMonitor(listener: NeighborUpdateListener?) {
    }

    override fun registerMyInterface(name: String?) {
    }

    override fun usePlatformShell(): Boolean = false

    override fun checkPlatformShell() {
        throw IllegalStateException("platform shell not supported")
    }

    override fun openShellSession(
        user: PlatformUser?,
        command: String?,
        environ: StringIterator?,
        term: String?,
        rows: Int,
        cols: Int,
    ): ShellSession {
        throw IllegalStateException("platform shell not supported")
    }

    override fun lookupUser(username: String?): PlatformUser {
        throw IllegalStateException("lookup user not supported")
    }

    override fun lookupSFTPServer(): String {
        throw IllegalStateException("sftp not supported")
    }

    override fun readSystemSSHHostKey(): String {
        throw IllegalStateException("not supported")
    }

    override fun tailscaleHostname(): String {
        return "${Build.MANUFACTURER} ${Build.MODEL}"
    }

    override fun usePlatformBridge(): Boolean = false

    override fun createBridge(options: BridgeOptions?): BridgeSession {
        throw IllegalStateException("platform bridge not supported")
    }

    private class InterfaceArray(
        private val iterator: Iterator<LibboxNetworkInterface>,
    ) : NetworkInterfaceIterator {
        override fun hasNext(): Boolean = iterator.hasNext()
        override fun next(): LibboxNetworkInterface = iterator.next()
    }

    class StringArray(private val iterator: Iterator<String>) : StringIterator {
        override fun len(): Int = 0
        override fun hasNext(): Boolean = iterator.hasNext()
        override fun next(): String = iterator.next()
    }

    private fun StringIterator.toList(): List<String> {
        val list = mutableListOf<String>()
        while (hasNext()) {
            list.add(next())
        }
        return list
    }
}
