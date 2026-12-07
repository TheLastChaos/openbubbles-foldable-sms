package com.bluebubbles.messaging.services.sms

import android.Manifest
import android.app.Activity
import android.app.Application
import android.app.Notification
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Looper
import android.provider.Telephony.Sms
import android.telephony.SubscriptionManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadows.ShadowContentResolver
import org.robolectric.shadows.ShadowNotificationManager
import org.robolectric.shadows.ShadowTelephony
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [33])
class SmsInboxReceiverTest {
    private lateinit var app: Application
    private lateinit var provider: InboxProvider

    @Before
    fun setUp() {
        app = RuntimeEnvironment.getApplication()
        provider = InboxProvider()
        provider.attachInfo(app, ProviderInfo().apply { authority = "sms" })
        ShadowContentResolver.registerProviderInternal("sms", provider)
        ShadowTelephony.ShadowSms.setDefaultSmsPackage(null)
        assertNull(Sms.getDefaultSmsPackage(app))
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
    }

    @Test
    fun multipartDeliveryIsStoredOnceAndNotifiedWithoutAVisibleDefaultPackageOrActivity() {
        deliver()
        val row = provider.rows.single()
        assertEquals("+15550101", row.getAsString(Sms.ADDRESS))
        assertEquals("abcd", row.getAsString(Sms.BODY))
        assertEquals(0, row.getAsInteger(Sms.READ))
        assertEquals(0, row.getAsInteger(Sms.SEEN))
        assertEquals(7, row.getAsInteger(Sms.SUBSCRIPTION_ID))
        val notification = notifications().getNotification("local-sms", 21)
        assertNotNull(notification)
        assertEquals("abcd", notification.extras.getCharSequence(Notification.EXTRA_TEXT))
        val openChat = shadowOf(notification.contentIntent).savedIntent
        assertEquals("com.bluebubbles.messaging.OPEN_LOCAL_SMS", openChat.action)
        assertEquals("+15550101", openChat.data?.schemeSpecificPart)
    }

    @Test
    fun notificationPermissionIsOptionalForInboxStorage() {
        shadowOf(app).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        deliver()
        assertEquals("abcd", provider.rows.single().getAsString(Sms.BODY))
        assertNull(notifications().getNotification("local-sms", 21))
    }

    @Test
    fun aMessageAlreadyStoredByAndroidIsNotInsertedAgain() {
        provider.rows.add(ContentValues().apply { put(Sms.BODY, "abcd") })
        deliver(existing = provider.rowUri)
        assertEquals(1, provider.rows.size)
        assertNotNull(notifications().getNotification("local-sms", 21))
    }

    @Test
    @Config(shadows = [FailingNotifications::class])
    fun aNotificationServiceFailureAfterInsertionStillCompletesDelivery() {
        deliver()
        assertTrue(FailingNotifications.postAttempted)
        assertEquals("abcd", provider.rows.single().getAsString(Sms.BODY))
    }

    @Implements(NotificationManager::class)
    class FailingNotifications : ShadowNotificationManager() {
        companion object { var postAttempted = false }

        @Implementation
        override fun notify(tag: String?, id: Int, notification: Notification) {
            postAttempted = true
            throw SecurityException("Notifications blocked for test")
        }
    }

    private fun notifications() = shadowOf(requireNotNull(app.getSystemService(NotificationManager::class.java)))

    private fun deliver(existing: Uri? = null) {
        // GSM SMS-DELIVER, +15550101, UCS-2, two parts sharing concatenation reference 2A.
        val header = "00400891515510100008622170210000000A0500032A02"
        fun pdu(part: String) = (header + part).chunked(2).map { it.toInt(16).toByte() }.toByteArray()
        val intent = Intent(Sms.Intents.SMS_DELIVER_ACTION).apply {
            component = ComponentName(app, SmsInboxReceiver::class.java)
            putExtra("format", "3gpp")
            putExtra("pdus", arrayOf(pdu("0100610062"), pdu("0200630064")))
            putExtra(SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX, 7)
            if (existing != null) putExtra("uri", existing.toString())
        }
        var finalCode: Int? = null
        val complete = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) { finalCode = resultCode }
        }
        app.sendOrderedBroadcast(intent, null, complete, null, Activity.RESULT_OK, null, null)
        shadowOf(Looper.getMainLooper()).idle()
        // The native receiver completes all provider and notification work on this worker.
        carrierStoreWorker.submit {}.get(5, TimeUnit.SECONDS)
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(Activity.RESULT_OK, finalCode)
    }

    private class InboxProvider : ContentProvider() {
        val rowUri: Uri = ContentUris.withAppendedId(Sms.CONTENT_URI, 11)
        val rows = mutableListOf<ContentValues>()
        override fun onCreate() = true

        override fun insert(uri: Uri, values: ContentValues?): Uri {
            check(uri == Sms.Inbox.CONTENT_URI)
            rows.add(ContentValues(requireNotNull(values)))
            return rowUri
        }

        override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                           selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
            check(uri == rowUri)
            return MatrixCursor(requireNotNull(projection)).apply {
                if (rows.isNotEmpty()) addRow(projection.map { column ->
                    when (column) {
                        Sms.THREAD_ID -> 21L
                        Sms._ID -> 11L
                        else -> null
                    }
                })
            }
        }

        override fun getType(uri: Uri): String? = null
        override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = error("Unexpected delete")
        override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = error("Unexpected update")
    }
}
