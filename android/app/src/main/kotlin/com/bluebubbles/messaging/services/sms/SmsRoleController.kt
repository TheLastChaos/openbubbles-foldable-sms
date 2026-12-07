package com.bluebubbles.messaging.services.sms

import android.app.role.RoleManager
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Telephony
import androidx.activity.result.contract.ActivityResultContracts
import com.bluebubbles.messaging.MainActivity
import io.flutter.plugin.common.MethodChannel

class SmsRoleController(private val activity: MainActivity) {
    private var pending: MethodChannel.Result? = null
    private val launcher = activity.registerForActivityResult(ActivityResultContracts.StartActivityForResult()) {
        val result = pending
        pending = null
        result?.success(status())
    }

    fun status(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = activity.getSystemService(RoleManager::class.java)
            return when {
                roles == null || !roles.isRoleAvailable(RoleManager.ROLE_SMS) -> "unavailable"
                roles.isRoleHeld(RoleManager.ROLE_SMS) -> "held"
                else -> "available"
            }
        }
        return when {
            !activity.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY) -> "unavailable"
            Telephony.Sms.getDefaultSmsPackage(activity) == activity.packageName -> "held"
            else -> "available"
        }
    }

    @Suppress("DEPRECATION")
    fun request(result: MethodChannel.Result) {
        val current = status()
        if (current != "available") {
            result.success(current)
            return
        }
        if (pending != null) {
            result.error("request-pending", "A default SMS app dialog is already open.", null)
            return
        }
        pending = result
        try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                checkNotNull(activity.getSystemService(RoleManager::class.java)).createRequestRoleIntent(RoleManager.ROLE_SMS)
            } else {
                Intent(Telephony.Sms.Intents.ACTION_CHANGE_DEFAULT)
                    .putExtra(Telephony.Sms.Intents.EXTRA_PACKAGE_NAME, activity.packageName)
            }
            launcher.launch(intent)
        } catch (_: RuntimeException) {
            pending = null
            result.error("role-unavailable", "Android could not open the default SMS app dialog.", null)
        }
    }

    fun dispose() {
        val result = pending
        pending = null
        result?.success(status())
        launcher.unregister()
    }
}
