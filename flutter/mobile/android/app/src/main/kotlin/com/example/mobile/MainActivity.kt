package com.example.mobile

import android.location.Geocoder
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val addressSearchExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.plateshare/address_search"
        ).setMethodCallHandler { call, result ->
            if (call.method != "searchAddresses") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val query = call.argument<String>("query")?.trim()
            if (query.isNullOrEmpty()) {
                result.error("INVALID_QUERY", "An address query is required.", null)
                return@setMethodCallHandler
            }

            if (!Geocoder.isPresent()) {
                result.error("UNAVAILABLE", "Android Geocoder is unavailable.", null)
                return@setMethodCallHandler
            }

            addressSearchExecutor.execute {
                try {
                    @Suppress("DEPRECATION")
                    val addresses = Geocoder(this).getFromLocationName(query, 5)
                        .orEmpty()
                        .mapNotNull { it.getAddressLine(0)?.trim() }
                        .filter { it.isNotEmpty() }
                        .distinct()

                    mainHandler.post { result.success(addresses) }
                } catch (error: IOException) {
                    mainHandler.post {
                        result.error(
                            "GEOCODER_ERROR",
                            "Unable to search for addresses.",
                            error.message
                        )
                    }
                }
            }
        }
    }

    override fun onDestroy() {
        addressSearchExecutor.shutdown()
        super.onDestroy()
    }
}
