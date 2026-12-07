package com.bluebubbles.messaging.services.sms

import android.app.Activity
import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.provider.Telephony
import android.telephony.PhoneNumberUtils
import com.bluebubbles.telephony_plus.send.SendSms
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class SmsQuickReplyService : Service() {
    private var latestStart = 0
    private var pendingSends = 0

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        latestStart = startId
        val address = intent?.data?.takeIf { it.fragment == null }?.schemeSpecificPart?.trim()
        val body = intent?.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() ?: intent?.getStringExtra("sms_body")
        if (intent?.action != "android.intent.action.RESPOND_VIA_MESSAGE" ||
            Telephony.Sms.getDefaultSmsPackage(this) != packageName ||
            intent.data?.scheme !in setOf("sms", "smsto") ||
            address == null || !address.matches(Regex("[+0-9 ().-]+")) || body.isNullOrBlank() ||
            intent.hasExtra(Intent.EXTRA_SUBJECT) || intent.hasExtra("subject") ||
            intent.hasExtra(Intent.EXTRA_STREAM) || intent.clipData != null) {
            stopIfIdle()
            return START_NOT_STICKY
        }
        val number = PhoneNumberUtils.stripSeparators(address)
        if (!number.matches(Regex("\\+?[0-9]+"))) {
            stopIfIdle()
            return START_NOT_STICKY
        }

        pendingSends++
        val call = MethodCall("send-sms", mapOf("address" to number, "message" to body))
        SendSms.send(applicationContext, call, object : MethodChannel.Result {
            override fun success(result: Any?) = finish(result == Activity.RESULT_OK)
            override fun error(code: String, message: String?, details: Any?) = finish(false)
            override fun notImplemented() = finish(false)
            private fun finish(sent: Boolean) {
                try {
                    if (!sent) CarrierNotifications.unconfirmedQuickReply(applicationContext, startId, number, body)
                } finally {
                    pendingSends--
                    stopIfIdle()
                }
            }
        })
        return START_NOT_STICKY
    }

    private fun stopIfIdle() {
        if (pendingSends == 0) stopSelfResult(latestStart)
    }
}
