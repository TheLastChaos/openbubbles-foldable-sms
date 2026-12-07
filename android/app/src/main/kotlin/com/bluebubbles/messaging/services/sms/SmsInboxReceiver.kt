package com.bluebubbles.messaging.services.sms

import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Telephony
import android.telephony.SubscriptionManager
import android.util.Log
import java.util.concurrent.Executors

internal val carrierStoreWorker = Executors.newSingleThreadExecutor()

internal fun BroadcastReceiver.receiveAsDefault(context: Context, handle: (Context) -> Unit) {
    val app = context.applicationContext
    val pending = goAsync()
    carrierStoreWorker.execute {
        try {
            if (Telephony.Sms.getDefaultSmsPackage(app) == app.packageName) handle(app)
        } catch (_: Exception) {
            pending.resultCode = Telephony.Sms.Intents.RESULT_SMS_GENERIC_ERROR
            Log.e("OpenBubblesSMS", "Unable to process an incoming carrier message")
        } finally {
            pending.finish()
        }
    }
}

@Suppress("DEPRECATION")
internal fun Intent.subscriptionId(): Int {
    val subscription = extras?.get(SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX) ?: extras?.get("subscription")
    return (subscription as? Number)?.toInt() ?: SubscriptionManager.INVALID_SUBSCRIPTION_ID
}

class SmsInboxReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return
        receiveAsDefault(context) { app ->
            val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent)
            val first = parts.firstOrNull() ?: return@receiveAsDefault
            val address = first.displayOriginatingAddress ?: first.originatingAddress ?: return@receiveAsDefault
            val body = parts.joinToString("") { it.displayMessageBody ?: it.messageBody.orEmpty() }
            // Some Android builds persist the SMS first and supply its provider URI.
            val stored = intent.getStringExtra("uri")?.let(Uri::parse)
            if (stored?.scheme == "content" && stored.authority == "sms") {
                val storedThread = app.contentResolver.query(stored, arrayOf(Telephony.Sms.THREAD_ID), null, null, null)
                    ?.use { if (it.moveToFirst()) it.getLong(0) else null }
                if (storedThread != null) {
                    CarrierNotifications.incomingSms(app, storedThread, address, body)
                    return@receiveAsDefault
                }
            }
            val threadId = Telephony.Threads.getOrCreateThreadId(app, address)
            val values = ContentValues().apply {
                put(Telephony.Sms.ADDRESS, address)
                put(Telephony.Sms.THREAD_ID, threadId)
                put(Telephony.Sms.BODY, body)
                put(Telephony.Sms.DATE, System.currentTimeMillis())
                put(Telephony.Sms.DATE_SENT, first.timestampMillis)
                put(Telephony.Sms.READ, 0)
                put(Telephony.Sms.SEEN, 0)
                put(Telephony.Sms.PROTOCOL, first.protocolIdentifier)
                put(Telephony.Sms.REPLY_PATH_PRESENT, if (first.isReplyPathPresent) 1 else 0)
                put(Telephony.Sms.SERVICE_CENTER, first.serviceCenterAddress)
                val subscription = intent.subscriptionId()
                if (subscription >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subscription)
            }
            checkNotNull(app.contentResolver.insert(Telephony.Sms.Inbox.CONTENT_URI, values))
            CarrierNotifications.incomingSms(app, threadId, address, body)
        }
    }
}
