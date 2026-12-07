package com.bluebubbles.messaging.services.sms

import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SmsManager
import com.google.android.mms.pdu_alt.NotificationInd
import com.google.android.mms.pdu_alt.PduParser
import com.google.android.mms.pdu_alt.PduPersister

class MmsNotificationReceiver : BroadcastReceiver() {
    @Suppress("DEPRECATION")
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.WAP_PUSH_DELIVER_ACTION ||
            intent.type != "application/vnd.wap.mms-message") return
        receiveCarrierDelivery(context, "Incoming MMS notification") delivery@ { app ->
            val bytes = intent.getByteArrayExtra("data") ?: return@delivery
            val notification = PduParser(bytes).parse() as? NotificationInd ?: return@delivery
            val location = notification.contentLocation ?: return@delivery
            if (location.isEmpty()) return@delivery
            val subscription = intent.subscriptionId()
            val transactionId = notification.transactionId
            if (location.last() == '='.code.toByte() && transactionId != null && transactionId.isNotEmpty()) {
                val manager = if (subscription >= 0) SmsManager.getSmsManagerForSubscriptionId(subscription) else SmsManager.getDefault()
                if (manager.carrierConfigValues?.getBoolean(SmsManager.MMS_CONFIG_APPEND_TRANSACTION_ID) == true) {
                    notification.contentLocation = location + transactionId
                }
            }

            val selection = if (subscription >= 0) "ct_l=? AND m_type=? AND sub_id=?" else "ct_l=? AND m_type=?"
            val args = mutableListOf(notification.contentLocation.toString(Charsets.ISO_8859_1), notification.messageType.toString())
            if (subscription >= 0) args.add(subscription.toString())
            val existingId = app.contentResolver.query(
                Telephony.Mms.Inbox.CONTENT_URI, arrayOf("_id"), selection, args.toTypedArray(), null,
            )?.use { if (it.moveToFirst()) it.getLong(0) else null }
            if (existingId == null) {
                val uri = PduPersister.getPduPersister(app).persist(
                    notification, Telephony.Mms.Inbox.CONTENT_URI, true, false, null, subscription,
                ) ?: return@delivery
                CarrierNotifications.pendingMms(app, ContentUris.parseId(uri))
            }
        }
    }
}
