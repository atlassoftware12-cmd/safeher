package com.safeher.safeher

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Turns shake / power-button SOS back on after the phone restarts or the app updates. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED ->
                GuardService.sync(context, fromUi = false)
        }
    }
}
