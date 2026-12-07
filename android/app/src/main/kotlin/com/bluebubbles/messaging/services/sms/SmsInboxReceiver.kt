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

private const val LOG_TAG = "OpenBubblesSMS"
internal val carrierStoreWorker = Executors.newSingleThreadExecutor()

// The manifest requires the system broadcast permission for both DELIVER receivers.
// Android has already selected the delivery target before starting this process.
internal fun BroadcastReceiver.receiveCarrierDelivery(context: Context, operation: String, handle: (Context) -> Unit) {
    val app = context.applicationContext
    val ordered = isOrderedBroadcast
    val pending = goAsync()
    carrierStoreWorker.execute {
        try {
            handle(app)
        } catch (e: Exception) {
            if (ordered) pending.resultCode = Telephony.Sms.Intents.RESULT_SMS_GENERIC_ERROR
            Log.e(LOG_TAG, "$operation failed (${e.javaClass.simpleName})")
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

private data class InboxRow(val uri: Uri, val threadId: Long?)

// Some versions of Android persist SMS before delivery and attach its row URI.
@Suppress("DEPRECATION")
private fun Intent.prewrittenSmsRow(): Uri? {
    val uri = when (val value = extras?.get("uri")) {
        is Uri -> value
        is String -> Uri.parse(value)
        else -> return null
    }
    if (uri.scheme != "content" || uri.authority != "sms") return null
    val id = uri.lastPathSegment?.toLongOrNull() ?: return null
    val path = uri.pathSegments
    if (id <= 0 || !(path.size == 1 || (path.size == 2 && path.first() == "inbox"))) return null
    return uri
}

private fun Context.inspectInboxRow(uri: Uri): InboxRow? {
    try {
        val cursor = contentResolver.query(uri, arrayOf(Telephony.Sms.THREAD_ID), null, null, null)
            ?: return InboxRow(uri, null)
        return cursor.use {
            if (it.moveToFirst()) InboxRow(uri, it.getLong(0)) else null
        }
    } catch (e: RuntimeException) {
        // A failed read does not prove that the system-supplied row is missing.
        Log.w(LOG_TAG, "Could not read the SMS thread for a stored row (${e.javaClass.simpleName})")
        return InboxRow(uri, null)
    }
}

class SmsInboxReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return
        receiveCarrierDelivery(context, "Incoming SMS inbox delivery") { app ->
            val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent).orEmpty()
            val first = requireNotNull(parts.firstOrNull()) { "Missing SMS PDU" }
            val address = first.displayOriginatingAddress ?: first.originatingAddress
            val body = parts.joinToString("") { it.displayMessageBody ?: it.messageBody.orEmpty() }
            val suppliedRow = try {
                intent.prewrittenSmsRow()
            } catch (e: RuntimeException) {
                Log.w(LOG_TAG, "Could not read the optional SMS row URI (${e.javaClass.simpleName})")
                null
            }
            val prewritten = suppliedRow?.let { app.inspectInboxRow(it) }
            val row = prewritten ?: run {
                val values = ContentValues().apply {
                    put(Telephony.Sms.ADDRESS, address)
                    put(Telephony.Sms.BODY, body)
                    put(Telephony.Sms.DATE, System.currentTimeMillis())
                    put(Telephony.Sms.READ, 0)
                    put(Telephony.Sms.SEEN, 0)
                    try {
                        put(Telephony.Sms.DATE_SENT, first.timestampMillis)
                        put(Telephony.Sms.PROTOCOL, first.protocolIdentifier)
                        put(Telephony.Sms.REPLY_PATH_PRESENT, if (first.isReplyPathPresent) 1 else 0)
                        put(Telephony.Sms.SERVICE_CENTER, first.serviceCenterAddress)
                        val subscription = intent.subscriptionId()
                        if (subscription >= 0) put(Telephony.Sms.SUBSCRIPTION_ID, subscription)
                    } catch (e: RuntimeException) {
                        Log.w(LOG_TAG, "Could not read optional SMS metadata (${e.javaClass.simpleName})")
                    }
                }
                // The SMS provider assigns the thread when it stores the message.
                val uri = checkNotNull(app.contentResolver.insert(Telephony.Sms.Inbox.CONTENT_URI, values))
                app.inspectInboxRow(uri) ?: InboxRow(uri, null)
            }
            Log.d(LOG_TAG, "Incoming SMS stored in the system inbox")
            try {
                val key = row.threadId?.takeIf { it > 0 } ?: -(row.uri.lastPathSegment?.toLongOrNull() ?: 1L)
                CarrierNotifications.incomingSms(app, key, address, body)
            } catch (e: RuntimeException) {
                Log.w(LOG_TAG, "Stored incoming SMS but could not post its notification (${e.javaClass.simpleName})")
            }
        }
    }
}
