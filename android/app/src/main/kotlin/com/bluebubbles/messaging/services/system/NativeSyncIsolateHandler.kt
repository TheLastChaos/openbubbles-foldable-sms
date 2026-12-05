package com.bluebubbles.messaging.services.system

import android.content.Context
import android.util.Log
import com.bluebubbles.messaging.Constants
import com.bluebubbles.messaging.models.MethodCallHandlerImpl
import com.bluebubbles.messaging.services.backend_ui_interop.MethodCallHandler
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.embedding.engine.loader.ApplicationInfoLoader
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.FlutterCallbackInformation
import io.flutter.view.FlutterMain
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine

class NativeSyncIsolateHandler : MethodCallHandlerImpl() {
    companion object {
        const val tag = "native-sync-isolate"

        var engine: FlutterEngine? = null
    }

    override fun handleMethodCall(
        call: MethodCall,
        mainresult: MethodChannel.Result,
        mainContext: Context
    ) {
        val context = mainContext.applicationContext

        var param = call.argument<Boolean>("close") ?: false
        if (param) {
            engine?.destroy()
            engine = null
            mainresult.success(null)
            return
        }

        if (engine != null) {
            mainresult.success(null)
            return
        }

        val callbackHandle = context.getSharedPreferences("FlutterSharedPreferences", 0)
            .getLong("flutter.backgroundSyncIsolate", -1)
        val callbackInfo = FlutterCallbackInformation.lookupCallbackInformation(callbackHandle)
        if (callbackInfo == null) {
            mainresult.error("SYNC_CALLBACK_MISSING", "iCloud sync is unavailable until app startup finishes.", null)
            return
        }

        FlutterMain.startInitialization(context)
        FlutterMain.ensureInitializationComplete(context, null)

        Log.d(Constants.logTag, "Loading callback info")
        val info = ApplicationInfoLoader.load(context)
        val workerEngine = FlutterEngine(context)
        engine = workerEngine
        var ready = false
        MethodChannel(workerEngine.dartExecutor.binaryMessenger, Constants.methodChannel)
            .setMethodCallHandler { workerCall, result ->
                when (workerCall.method) {
                    "ready" -> {
                        if (!ready) {
                            ready = true
                            mainresult.success(null)
                        }
                        result.success(null)
                    }
                    "exit" -> {
                        if (!ready) {
                            mainresult.error("SYNC_START_FAILED", "iCloud sync could not start.", null)
                        }
                        result.success(null)
                        engine = null
                        workerEngine.destroy()
                    }
                    else -> MethodCallHandler().methodCallHandler(workerCall, result, context)
                }
            }
        val callback = DartExecutor.DartCallback(context.assets, info.flutterAssetsDir, callbackInfo)

        Log.d(Constants.logTag, "Executing Dart callback")
        workerEngine.dartExecutor.executeDartCallback(callback)
    }
}