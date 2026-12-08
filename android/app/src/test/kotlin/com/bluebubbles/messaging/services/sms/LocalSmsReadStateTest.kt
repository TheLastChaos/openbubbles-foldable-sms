package com.bluebubbles.messaging.services.sms

import android.app.Application
import android.app.role.RoleManager
import android.content.ContentProvider
import android.content.ContentValues
import android.content.pm.ProviderInfo
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Looper
import android.os.Process
import android.provider.Telephony.Sms
import io.flutter.plugin.common.MethodChannel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowContentResolver
import org.robolectric.shadows.ShadowRoleManager
import java.util.concurrent.TimeUnit

@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [33])
class LocalSmsReadStateTest {
    private lateinit var app: Application
    private lateinit var provider: ReadStateProvider

    @Before
    fun setUp() {
        app = RuntimeEnvironment.getApplication()
        provider = ReadStateProvider()
        provider.attachInfo(app, ProviderInfo().apply { authority = "sms" })
        ShadowContentResolver.registerProviderInternal("sms", provider)
    }

    @After
    fun tearDown() = provider.db.close()

    @Test
    fun togglesOnlyTheChosenInboxRowEvenWithANewerOutgoingMessage() {
        ShadowRoleManager.addRoleHolder(RoleManager.ROLE_SMS, app.packageName, Process.myUserHandle())
        assertEquals(true, mark(2, true))
        assertEquals(listOf(0, 1, 1, 0), provider.columnValues("read"))
        assertEquals(true, mark(2, false))
        assertEquals(listOf(0, 0, 1, 0), provider.columnValues("read"))
        assertEquals(listOf(0, 1, 1, 0), provider.columnValues("seen"))
        assertEquals(false, mark(3, false))
        assertEquals(listOf(0, 0, 1, 0), provider.columnValues("read"))
    }

    @Test
    fun anotherDefaultAppRetainsOwnershipOfTheSharedStore() {
        assertEquals(false, mark(2, true))
        assertEquals(listOf(0, 0, 1, 0), provider.columnValues("read"))
    }

    private fun mark(id: Long, read: Boolean): Any? {
        var answer: Any? = null
        SmsReadState.markRead(app, id, object : MethodChannel.Result {
            override fun success(result: Any?) { answer = result }
            override fun error(code: String, message: String?, details: Any?) { answer = code }
            override fun notImplemented() { answer = "not implemented" }
        }, messageRead = read)
        carrierStoreWorker.submit {}.get(5, TimeUnit.SECONDS)
        shadowOf(Looper.getMainLooper()).idle()
        return answer
    }

    private class ReadStateProvider : ContentProvider() {
        val db: SQLiteDatabase = SQLiteDatabase.create(null)

        override fun onCreate(): Boolean {
            db.execSQL("CREATE TABLE sms (_id INTEGER PRIMARY KEY, thread_id INTEGER, type INTEGER, read INTEGER, seen INTEGER)")
            db.execSQL("INSERT INTO sms VALUES (1,7,1,0,0), (2,7,1,0,0), (3,7,2,1,1), (4,8,1,0,0)")
            return true
        }

        fun columnValues(column: String): List<Int> =
            db.query("sms", arrayOf(column), null, null, null, null, "_id").use { cursor ->
                buildList { while (cursor.moveToNext()) add(cursor.getInt(0)) }
            }

        private fun where(uri: Uri, selection: String?): String? {
            val conditions = listOfNotNull(
                uri.lastPathSegment?.toLongOrNull()?.let { "_id = $it" },
                if (uri.pathSegments.firstOrNull() == "inbox") "type = ${Sms.MESSAGE_TYPE_INBOX}" else null,
                selection?.let { "($it)" },
            )
            return conditions.joinToString(" AND ").ifEmpty { null }
        }

        override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                           selectionArgs: Array<out String>?, sortOrder: String?): Cursor =
            db.query("sms", projection, where(uri, selection), selectionArgs, null, null, sortOrder)

        override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int =
            db.update("sms", values, where(uri, selection), selectionArgs)

        override fun getType(uri: Uri): String? = null
        override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = error("Unexpected delete")
        override fun insert(uri: Uri, values: ContentValues?): Uri = error("Unexpected insert")
    }
}
