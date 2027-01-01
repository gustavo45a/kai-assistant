package com.tuproyecto.kai.kai_app

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import android.graphics.Bitmap
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CodingErrorAction
import java.util.concurrent.Executors

/** Entrega cada pieza de texto del motor nativo. Devuelve true para detener la generación. */
interface ZListener {
    fun onToken(bytes: ByteArray): Boolean
}

/** Progreso de la generación de imágenes. Devuelve true para cancelar. */
interface ZImageListener {
    fun onProgress(step: Int, total: Int, message: String): Boolean
}

/** Motor de inferencia Z (librería nativa libzynoox_z.so). Sin el motor, available() es false. */
object ZEngine {
    private val loaded: Boolean = try {
        System.loadLibrary("zynoox_z")
        true
    } catch (e: UnsatisfiedLinkError) {
        false
    }

    fun available(): Boolean = loaded && nativeAvailable()

    fun kind(): Int = if (available()) nativeKind() else 0

    @JvmStatic external fun nativeAvailable(): Boolean
    @JvmStatic external fun nativeKind(): Int
    @JvmStatic external fun nativeLoad(path: String, threads: Int, contextSize: Int): Boolean
    @JvmStatic external fun nativeGenerate(
        prompt: String, temperature: Float, topK: Int, topP: Float, repeatPenalty: Float, maxTokens: Int, listener: ZListener,
    ): Int
    @JvmStatic external fun nativeStop()
    @JvmStatic external fun nativeFree()

    // Generación de imágenes (Z Imagen)
    fun imageAvailable(): Boolean = loaded && nativeImageAvailable()
    @JvmStatic external fun nativeImageAvailable(): Boolean
    @JvmStatic external fun nativeImageLoad(dir: String, threads: Int): Boolean
    @JvmStatic external fun nativeImageGenerate(prompt: String, size: Int, steps: Int, seed: Long, listener: ZImageListener): ByteArray?
    @JvmStatic external fun nativeImageCancel()
    @JvmStatic external fun nativeImageFree()
}

/** Canales de Flutter: `kai/zengine` (cargar, estado) y `kai/zengine_tokens` (texto en streaming). */
class ZEngineChannel(flutterEngine: FlutterEngine) {
    // Un solo hilo: el motor es global y no admite dos generaciones a la vez.
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "hub/zengine").setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(ZEngine.available())
                "kind" -> result.success(ZEngine.kind())
                "load" -> {
                    val path = call.argument<String>("path")
                    val threads = call.argument<Int>("threads") ?: 4
                    val contextSize = call.argument<Int>("contextSize") ?: 0
                    if (path == null || !ZEngine.available()) {
                        result.success(false)
                    } else {
                        worker.execute {
                            val ok = try { ZEngine.nativeLoad(path, threads, contextSize) } catch (e: Throwable) { false }
                            main.post { result.success(ok) }
                        }
                    }
                }
                "stop" -> { if (ZEngine.available()) ZEngine.nativeStop(); result.success(null) }
                "free" -> {
                    if (ZEngine.available()) {
                        ZEngine.nativeStop()
                        worker.execute { ZEngine.nativeFree() }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "hub/zengine_tokens").setStreamHandler(object : EventChannel.StreamHandler {
            @Volatile private var cancelled = false
            @Volatile private var running = false

            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                val args = arguments as? Map<*, *>
                val prompt = args?.get("prompt") as? String
                if (events == null || prompt == null || !ZEngine.available()) {
                    events?.error("Z_UNAVAILABLE", "El motor Z no está disponible.", null)
                    return
                }
                cancelled = false
                val temperature = (args["temperature"] as? Number)?.toFloat() ?: 0.7f
                val topK = (args["topK"] as? Number)?.toInt() ?: 40
                val topP = (args["topP"] as? Number)?.toFloat() ?: 0.9f
                val repeat = (args["repeatPenalty"] as? Number)?.toFloat() ?: 1.1f
                val maxTokens = (args["maxTokens"] as? Number)?.toInt() ?: 256

                running = true
                worker.execute {
                    // Un token puede traer medio carácter UTF-8: se acumulan bytes y solo se envía lo completo.
                    val decoder = Charsets.UTF_8.newDecoder()
                        .onMalformedInput(CodingErrorAction.REPLACE)
                        .onUnmappableCharacter(CodingErrorAction.REPLACE)
                    var pending = ByteArray(0)
                    val listener = object : ZListener {
                        override fun onToken(bytes: ByteArray): Boolean {
                            if (cancelled) return true
                            val all = pending + bytes
                            val out = CharBuffer.allocate(all.size + 2)
                            val input = ByteBuffer.wrap(all)
                            decoder.decode(input, out, false)
                            pending = ByteArray(input.remaining()).also { input.get(it) }
                            out.flip()
                            if (out.hasRemaining()) {
                                val text = out.toString()
                                main.post { if (!cancelled) events.success(text) }
                            }
                            return false
                        }
                    }
                    val n = try {
                        ZEngine.nativeGenerate(prompt, temperature, topK, topP, repeat, maxTokens, listener)
                    } catch (e: Throwable) { -1 }
                    running = false
                    main.post {
                        if (cancelled) return@post
                        if (n < 0) events.error("Z_FAILED", "El motor Z no pudo generar la respuesta.", null)
                        else events.endOfStream()
                    }
                }
            }

            override fun onCancel(arguments: Any?) {
                cancelled = true
                // Solo se detiene si esta generación sigue en curso: un aviso tardío no debe cortar la siguiente.
                if (running && ZEngine.available()) ZEngine.nativeStop()
            }
        })
    }
}

/**
 * Canales de Flutter para Z Imagen: `kai/zimage` (disponible, cargar, generar, cancelar, liberar) y
 * `kai/zimage_progress` (avisos de progreso mientras se genera).
 */
class ZImageChannel(flutterEngine: FlutterEngine) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var sink: EventChannel.EventSink? = null

    init {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "hub/zimage_progress").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
            override fun onCancel(arguments: Any?) { sink = null }
        })
        MethodChannel(messenger, "hub/zimage").setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(ZEngine.imageAvailable())
                "load" -> {
                    val dir = call.argument<String>("dir")
                    val threads = call.argument<Int>("threads") ?: 4
                    if (dir == null || !ZEngine.imageAvailable()) { result.success(false); return@setMethodCallHandler }
                    worker.execute {
                        val ok = try { ZEngine.nativeImageLoad(dir, threads) } catch (e: Throwable) { false }
                        main.post { result.success(ok) }
                    }
                }
                "generate" -> {
                    val prompt = call.argument<String>("prompt")
                    val out = call.argument<String>("out")
                    val size = call.argument<Int>("size") ?: 512
                    val steps = call.argument<Int>("steps") ?: 1
                    val seed = (call.argument<Number>("seed") ?: 0).toLong()
                    if (prompt == null || out == null || !ZEngine.imageAvailable()) { result.success(null); return@setMethodCallHandler }
                    worker.execute {
                        val listener = object : ZImageListener {
                            override fun onProgress(step: Int, total: Int, message: String): Boolean {
                                main.post { sink?.success(mapOf("step" to step, "total" to total, "message" to message)) }
                                return false
                            }
                        }
                        val path: String? = try {
                            val rgb = ZEngine.nativeImageGenerate(prompt, size, steps, seed, listener)
                            if (rgb == null) null else {
                                val px = IntArray(size * size)
                                for (i in px.indices) {
                                    val r = rgb[i * 3].toInt() and 0xFF
                                    val g = rgb[i * 3 + 1].toInt() and 0xFF
                                    val b = rgb[i * 3 + 2].toInt() and 0xFF
                                    px[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
                                }
                                val bmp = Bitmap.createBitmap(px, size, size, Bitmap.Config.ARGB_8888)
                                FileOutputStream(File(out)).use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
                                bmp.recycle()
                                out
                            }
                        } catch (e: Throwable) { null }
                        main.post { result.success(path) }
                    }
                }
                "cancel" -> { if (ZEngine.imageAvailable()) ZEngine.nativeImageCancel(); result.success(null) }
                "free" -> { if (ZEngine.imageAvailable()) worker.execute { ZEngine.nativeImageFree() }; result.success(null) }
                else -> result.notImplemented()
            }
        }
    }
}
