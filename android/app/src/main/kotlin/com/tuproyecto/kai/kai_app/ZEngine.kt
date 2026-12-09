package com.tuproyecto.kai.kai_app

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CodingErrorAction
import java.util.concurrent.Executors

/** Entrega cada pieza de texto del motor nativo. Devuelve true para detener la generación. */
interface ZListener {
    fun onToken(bytes: ByteArray): Boolean
}

/** Motor de inferencia Z (librería nativa libkai_z.so). Sin el motor, available() es false. */
object ZEngine {
    private val loaded: Boolean = try {
        System.loadLibrary("kai_z")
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
}

/** Canales de Flutter: `kai/zengine` (cargar, estado) y `kai/zengine_tokens` (texto en streaming). */
class ZEngineChannel(flutterEngine: FlutterEngine) {
    // Un solo hilo: el motor es global y no admite dos generaciones a la vez.
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    init {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "kai/zengine").setMethodCallHandler { call, result ->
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

        EventChannel(messenger, "kai/zengine_tokens").setStreamHandler(object : EventChannel.StreamHandler {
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
