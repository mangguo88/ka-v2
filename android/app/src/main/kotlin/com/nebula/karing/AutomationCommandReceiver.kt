package com.nebula.karing

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import java.io.File
import org.json.JSONObject

class AutomationCommandReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_CONNECT = "com.nebula.karing.action.CONNECT"
        const val ACTION_DISCONNECT = "com.nebula.karing.action.DISCONNECT"
        const val ACTION_RECONNECT = "com.nebula.karing.action.RECONNECT"
    }
    // karing-v2: the whitelist lives in the Flutter setting file
    // (filesDir/app_flutter/karing_setting.json); SettingManager also
    // sync-writes vpn_service.json next to it and in filesDir on every
    // save. Read the setting file first (authoritative, so revoking a
    // package takes effect), fall back to the synced copies.
    private fun whitelistFiles(context: Context): List<File> {
        return listOf(
                File(File(context.filesDir, "app_flutter"), "karing_setting.json"),
                File(context.filesDir, io.nebula.vpn_service.VpnServiceImpl.service_file_name),
                File(
                        File(context.filesDir, "app_flutter"),
                        io.nebula.vpn_service.VpnServiceImpl.service_file_name
                )
        )
    }

    private fun readAllowedSenderPackages(context: Context): Set<String> {
        for (file in whitelistFiles(context)) {
            try {
                if (!file.exists()) continue
                val content = file.readText()
                if (content.isBlank()) continue
                val allowed = JSONObject(content).optJSONArray("allowed_sender_packages")
                        ?: continue
                val result = mutableSetOf<String>()
                for (i in 0 until allowed.length()) {
                    val item = allowed.optString(i)
                    if (item.isNotBlank()) result.add(item)
                }
                // First readable file wins, even when empty: an empty
                // whitelist in the setting file means the user cleared
                // it, stale synced copies must not resurrect entries.
                return result
            } catch (e: Exception) {}
        }
        return emptySet()
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val senderPackage =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    getSentFromPackage()
                } else {
                    null
                }
        // karing-v2: default deny. An empty whitelist (or an unknown
        // sender on old Android) must not let any app control the
        // connection; the user has to whitelist a package first.
        val allowedSenderPackagesSet = readAllowedSenderPackages(context)
        if (senderPackage == null ||
                        !allowedSenderPackagesSet.contains(senderPackage)
        ) {
            return
        }

        val action = intent?.action ?: return
        when (action) {
            ACTION_CONNECT -> connect(context)
            ACTION_DISCONNECT -> disconnect(context)
            ACTION_RECONNECT -> reconnect(context)
        }
    }

    private fun connect(context: Context) {
        val serviceIntent = createServiceIntent(context)
        serviceIntent.action = io.nebula.vpn_service.VpnServiceImpl.ACTION_START
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(serviceIntent)
        } else {
            context.startService(serviceIntent)
        }
    }

    private fun disconnect(context: Context) {
        val serviceIntent = createServiceIntent(context)
        serviceIntent.action = io.nebula.vpn_service.VpnServiceImpl.ACTION_STOP
        context.startService(serviceIntent)
    }

    private fun reconnect(context: Context) {
        disconnect(context)
        connect(context)
    }

    private fun createServiceIntent(context: Context): Intent {
        val serviceIntent = Intent()
        serviceIntent.setClassName(
                context.packageName,
                io.nebula.vpn_service.VpnServiceImpl::class.java.name
        )
        serviceIntent.putExtra("actionBy", "automation")
        serviceIntent.putExtra("source", "broadcast")
        return serviceIntent
    }
}
