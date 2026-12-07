package com.bluebubbles.messaging.services.sms

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import com.bluebubbles.messaging.MainActivity
import com.bluebubbles.messaging.R

internal object CarrierNotifications {
    private const val CHANNEL_ID = "local-sms"

    private fun conversation(context: Context, address: String) =
        Intent("com.bluebubbles.messaging.OPEN_LOCAL_SMS", Uri.fromParts("smsto", address, null), context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    fun incomingSms(context: Context, threadId: Long, address: String, body: String) {
        post(context, "local-sms", threadId.toInt(), address, body, R.string.local_sms_new, conversation(context, address))
    }

    fun pendingMms(context: Context, rowId: Long) {
        post(context, "local-mms", rowId.toInt(), context.getString(R.string.local_mms_new),
            context.getString(R.string.local_mms_handoff), R.string.local_mms_new, Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
    }

    fun unconfirmedQuickReply(context: Context, startId: Int, address: String, text: String) {
        val intent = conversation(context, address).putExtra("sms_body", text)
            .addCategory("com.bluebubbles.messaging.REVIEW_SMS")
        post(context, "local-sms-quick-reply", startId, context.getString(R.string.local_sms_quick_reply_failed),
            context.getString(R.string.local_sms_review_draft), R.string.local_sms_quick_reply_failed, intent)
    }

    private fun post(context: Context, tag: String, id: Int, title: String, text: String, publicTitle: Int, intent: Intent) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL_ID, context.getString(R.string.local_sms_channel), NotificationManager.IMPORTANCE_HIGH,
            ))
        }
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setContentTitle(context.getString(publicTitle))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
        val publicVersion = builder.build()
        val open = PendingIntent.getActivity(context, id, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = builder.setPublicVersion(publicVersion)
            .setContentTitle(title).setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(open).build()
        manager.notify(tag, id, notification)
    }
}
