package io.nebula.vpn_service

import android.content.Intent
import android.net.VpnService
import android.os.IBinder

// Minimal stub: only exists to satisfy the call sites in the app
// (TileService, AutomationCommandReceiver). No real VPN logic; the service
// does nothing when started and the state is always DISCONNECTED.
class VpnServiceImpl : VpnService() {

    companion object {
        const val ACTION_START = "io.nebula.vpn_service.ACTION_START"
        const val ACTION_STOP = "io.nebula.vpn_service.ACTION_STOP"
        const val ACTION_START_RESULT = "io.nebula.vpn_service.ACTION_START_RESULT"
        // NOTE: intentionally spelled STOPED (not STOPPED) to match the call sites.
        const val ACTION_STOPED = "io.nebula.vpn_service.ACTION_STOPED"
        const val ACTION_STATE = "io.nebula.vpn_service.ACTION_STATE"

        const val service_file_name = "vpn_service.json"

        @JvmStatic
        fun getCurrentState(): VpnState {
            return VpnState.DISCONNECTED
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? {
        return null
    }
}
