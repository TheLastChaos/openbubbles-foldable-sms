package com.bluebubbles.messaging.services.sms

import android.Manifest
import android.app.Activity
import android.app.Application
import android.app.role.RoleManager
import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.net.Uri
import android.os.Looper
import android.os.Process
import android.provider.Telephony.Sms
import android.telephony.SmsManager
import com.bluebubbles.telephony_plus.send.SendSms
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowContentResolver
import org.robolectric.shadows.ShadowRoleManager
import org.robolectric.shadows.ShadowSmsManager
import org.robolectric.shadows.ShadowSubscriptionManager
import org.robolectric.shadows.ShadowTelephony
import java.time.Duration
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [33])
class OutgoingSmsTest {
    private lateinit var app: Application
    private lateinit var provider: OutboxProvider
    private lateinit var radio: ShadowSmsManager

    companion object {
        private const val SIM_ID = 7
        private const val RECIPIENT = "+15550101"
    }

    @Before
    fun setUp() {
        app = RuntimeEnvironment.getApplication()
        provider = OutboxProvider()
        provider.attachInfo(app, ProviderInfo().apply { authority = "sms" })
        ShadowContentResolver.registerProviderInternal("sms", provider)
        ShadowSubscriptionManager.setDefaultSmsSubscriptionId(SIM_ID)
        radio = shadowOf(requireNotNull(app.getSystemService(SmsManager::class.java)).createForSubscriptionId(SIM_ID))
        shadowOf(app).grantPermissions(Manifest.permission.SEND_SMS)
        ShadowTelephony.ShadowSms.setDefaultSmsPackage(null)
    }

    @Test
    fun defaultAppDispatchesAndMarksItsOwnRowSent() {
        holdSmsRole()
        val result = send("Hello")
        val transmission = requireNotNull(radio.lastSentTextMessageParams)
        assertEquals(RECIPIENT, transmission.destinationAddress)
        assertEquals("Hello", transmission.text)
        assertEquals(Sms.MESSAGE_TYPE_OUTBOX, provider.rows.single().getAsInteger(Sms.TYPE))
        assertTrue(result.statuses.isEmpty())

        transmission.sentIntent.send(Activity.RESULT_OK)
        awaitCondition("Flutter send result") { result.statuses.isNotEmpty() }
        assertEquals(listOf(Activity.RESULT_OK), result.statuses)
        val sent = provider.rows.single()
        assertEquals(Sms.MESSAGE_TYPE_SENT, sent.getAsInteger(Sms.TYPE))
        assertEquals(SIM_ID, sent.getAsInteger(Sms.SUBSCRIPTION_ID))
        assertEquals("Hello", sent.getAsString(Sms.BODY))
    }

    @Test
    fun lateConfirmationUpdatesHistoryOnceWithoutAnotherSend() {
        holdSmsRole()
        val result = send("Delayed confirmation")
        val transmission = requireNotNull(radio.lastSentTextMessageParams)
        radio.clearLastSentTextMessageParams()

        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(31))
        awaitCondition("send timeout") { result.statuses.isNotEmpty() }
        assertEquals(listOf(99999999), result.statuses)
        transmission.sentIntent.send(Activity.RESULT_OK)
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(provider.updated.await(5, TimeUnit.SECONDS))
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(Sms.MESSAGE_TYPE_SENT, provider.rows.single().getAsInteger(Sms.TYPE))
        assertEquals(listOf(99999999), result.statuses)
        assertNull(radio.lastSentTextMessageParams)
    }

    @Test
    fun nonDefaultAppDispatchesWithoutDuplicatingAndroidsSentRow() {
        val result = send("From another SMS app")
        val transmission = requireNotNull(radio.lastSentTextMessageParams)
        assertEquals(RECIPIENT, transmission.destinationAddress)
        transmission.sentIntent.send(Activity.RESULT_OK)
        awaitCondition("Flutter send result") { result.statuses.isNotEmpty() }
        assertEquals(listOf(Activity.RESULT_OK), result.statuses)
        assertTrue(provider.rows.isEmpty())
    }

    @Test
    fun multipartFailureMarksOneRowFailedAfterBothCallbacks() {
        holdSmsRole()
        val body = "a".repeat(215)
        val result = send(body)
        val transmission = requireNotNull(radio.lastSentMultipartTextMessageParams)
        assertEquals(body, transmission.parts.joinToString(""))
        assertTrue(transmission.sentIntents.size > 1)
        assertNull(radio.lastSentMultimediaMessageParams)

        transmission.sentIntents.last().send(SmsManager.RESULT_ERROR_NO_SERVICE)
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(result.statuses.isEmpty())
        transmission.sentIntents.dropLast(1).forEach { it.send(Activity.RESULT_OK) }
        awaitCondition("multipart send result") { result.statuses.isNotEmpty() }
        assertEquals(listOf(SmsManager.RESULT_ERROR_NO_SERVICE), result.statuses)
        val row = provider.rows.single()
        assertEquals(Sms.MESSAGE_TYPE_FAILED, row.getAsInteger(Sms.TYPE))
        assertEquals(body, row.getAsString(Sms.BODY))
    }

    private fun holdSmsRole() {
        ShadowRoleManager.addRoleHolder(RoleManager.ROLE_SMS, app.packageName, Process.myUserHandle())
        assertTrue(requireNotNull(app.getSystemService(RoleManager::class.java)).isRoleHeld(RoleManager.ROLE_SMS))
        // The role is authoritative even when package visibility prevents this lookup.
        assertNull(Sms.getDefaultSmsPackage(app))
    }

    private fun send(body: String): SendResult {
        val result = SendResult()
        SendSms.send(app, MethodCall("send-sms", mapOf("address" to RECIPIENT, "message" to body)), result)
        awaitCondition("dispatch on the selected SMS SIM") {
            radio.lastSentTextMessageParams != null || radio.lastSentMultipartTextMessageParams != null
        }
        return result
    }

    private fun awaitCondition(description: String, ready: () -> Boolean) {
        repeat(500) {
            shadowOf(Looper.getMainLooper()).idle()
            if (ready()) return
            Thread.sleep(10)
        }
        throw AssertionError("Timed out waiting for $description")
    }

    private class SendResult : MethodChannel.Result {
        val statuses = mutableListOf<Int>()
        override fun success(result: Any?) { statuses.add(result as Int) }
        override fun error(code: String, message: String?, details: Any?) = throw AssertionError(code)
        override fun notImplemented() = throw AssertionError("SMS sender unavailable")
    }

    private class OutboxProvider : ContentProvider() {
        val rows = mutableListOf<ContentValues>()
        val updated = CountDownLatch(1)
        override fun onCreate() = true

        override fun insert(uri: Uri, values: ContentValues?): Uri {
            check(uri == Sms.Outbox.CONTENT_URI)
            rows.add(ContentValues(requireNotNull(values)).apply { put(Sms.TYPE, Sms.MESSAGE_TYPE_OUTBOX) })
            return ContentUris.withAppendedId(Sms.CONTENT_URI, rows.size.toLong())
        }

        override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int {
            val row = rows[ContentUris.parseId(uri).toInt() - 1]
            if (row.getAsInteger(Sms.TYPE) != Sms.MESSAGE_TYPE_OUTBOX) return 0
            row.putAll(requireNotNull(values))
            updated.countDown()
            return 1
        }

        override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                           selectionArgs: Array<out String>?, sortOrder: String?): Cursor? = null
        override fun getType(uri: Uri): String? = null
        override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = error("Unexpected delete")
    }
}
