package com.niceledlamps

import android.content.Context
import android.hardware.ConsumerIrManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * Sends infrared remote codes through the phone's IR blaster.
 *
 * `ConsumerIrManager.transmit` blocks until the code has been sent, so it runs on
 * its own thread and never holds up the Bluetooth or Wi-Fi channels.
 */
object InfraredChannel {
    private const val NAME = "niceledlamps/ir"

    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger, context: Context) {
        val app = context.applicationContext
        MethodChannel(messenger, NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                "hasEmitter" -> result.success(hasEmitter(app))
                "transmit" -> {
                    val frequency = call.argument<Int>("frequency") ?: 0
                    val pattern = call.argument<List<Int>>("pattern")?.toIntArray() ?: IntArray(0)
                    worker.execute { transmit(app, frequency, pattern, result) }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun manager(context: Context): ConsumerIrManager? =
        context.getSystemService(Context.CONSUMER_IR_SERVICE) as? ConsumerIrManager

    private fun hasEmitter(context: Context): Boolean = try {
        manager(context)?.hasIrEmitter() == true
    } catch (_: Exception) {
        false
    }

    private fun transmit(
        context: Context,
        frequency: Int,
        pattern: IntArray,
        result: MethodChannel.Result,
    ) {
        try {
            val infrared = manager(context)
            if (infrared == null || !infrared.hasIrEmitter()) {
                main.post { result.error("no_emitter", "This phone has no IR blaster", null) }
                return
            }
            infrared.transmit(frequency, pattern)
            main.post { result.success(null) }
        } catch (error: Exception) {
            main.post { result.error("transmit_failed", error.message, null) }
        }
    }
}
