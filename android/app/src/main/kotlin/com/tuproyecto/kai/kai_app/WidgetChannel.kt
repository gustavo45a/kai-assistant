package com.tuproyecto.kai.kai_app

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Canal `kai/widget`: permite fijar el widget del zorrito desde la app (requestPinAppWidget), sin pasar por
 * la lista de widgets del lanzador, y diagnosticar si el sistema ve los widgets de la app.
 */
class WidgetChannel(flutterEngine: FlutterEngine, private val context: Context) {
    init {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kai/widget").setMethodCallHandler { call, result ->
            val manager = AppWidgetManager.getInstance(context)
            when (call.method) {
                "info" -> {
                    val providers = try {
                        manager.getInstalledProvidersForPackage(context.packageName, null).size
                    } catch (e: Throwable) { -1 }
                    val pin = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && try {
                        manager.isRequestPinAppWidgetSupported
                    } catch (e: Throwable) { false }
                    result.success(mapOf("providers" to providers, "pinSupported" to pin, "sdk" to Build.VERSION.SDK_INT,
                        "manufacturer" to Build.MANUFACTURER))
                }
                "pin" -> {
                    val fast = call.argument<Boolean>("fast") ?: false
                    val cls = if (fast) FoxWidgetFastProvider::class.java else FoxWidgetProvider::class.java
                    val ok = try {
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            manager.requestPinAppWidget(ComponentName(context, cls), null, null)
                    } catch (e: Throwable) { false }
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }
    }
}
