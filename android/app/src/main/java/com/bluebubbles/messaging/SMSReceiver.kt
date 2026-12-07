package com.bluebubbles.messaging

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import com.bluebubbles.messaging.services.rustpush.SMSAuthGateway


class SMSReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
        val body = buildString {
            for (message in messages) {
                val part = message?.messageBody ?: continue
                if (!part.startsWith("~")) append(part)
            }
        }
        SMSAuthGateway.processMessage(body)
    }
}