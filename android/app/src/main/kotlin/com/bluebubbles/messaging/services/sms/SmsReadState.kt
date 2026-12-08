package com.bluebubbles.messaging.services.sms

import android.app.NotificationManager
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.provider.Telephony.Sms
import io.flutter.plugin.common.MethodChannel

object SmsReadState {
    fun markRead(context: Context, throughId: Long?, result: MethodChannel.Result, messageRead: Boolean? = null) {
        val app = context.applicationContext
        if (throughId == null || throughId <= 0) {
            result.success(false)
            return
        }
        carrierStoreWorker.execute {
            try {
                result.success(updateRead(app, throughId, messageRead))
            } catch (e: RuntimeException) {
                result.error("sms_read_failed", e.javaClass.simpleName, null)
            }
        }
    }

    private fun updateRead(context: Context, throughId: Long, messageRead: Boolean?): Boolean {
        if (!context.isDefaultSmsApp()) return false
        val resolver = context.contentResolver
        val row = ContentUris.withAppendedId(Sms.CONTENT_URI, throughId)
        val threadId = resolver.query(row, arrayOf(Sms.THREAD_ID), null, null, null)?.use {
            if (it.moveToFirst()) it.getLong(0) else null
        } ?: return false
        val values = ContentValues().apply {
            put(Sms.READ, if (messageRead == false) 0 else 1)
            if (messageRead != false) put(Sms.SEEN, 1)
        }
        if (messageRead == null) {
            resolver.update(Sms.Inbox.CONTENT_URI, values,
                "type = ? AND thread_id = ? AND _id <= ? AND (read = 0 OR seen = 0)",
                arrayOf(Sms.MESSAGE_TYPE_INBOX.toString(), threadId.toString(), throughId.toString()))
        } else {
            val changed = resolver.update(row, values, "type = ?", arrayOf(Sms.MESSAGE_TYPE_INBOX.toString()))
            if (changed == 0 || !messageRead) return changed > 0
        }
        val allRead = resolver.query(Sms.Inbox.CONTENT_URI, arrayOf(Sms._ID),
            "thread_id = ? AND read = 0", arrayOf(threadId.toString()), null)?.use {
            !it.moveToFirst()
        } ?: false
        if (allRead) {
            val notifications = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notifications.cancel("local-sms", threadId.toInt())
        }
        return true
    }
}
