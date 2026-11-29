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
    private companion object {
        const val MAX_ADDRESS_RESULTS = 5
        const val STILLWATER_SOUTH = 36.0
        const val STILLWATER_WEST = -97.2
        const val STILLWATER_NORTH = 36.25
        const val STILLWATER_EAST = -96.9
    }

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
                    val addresses = searchAddressSuggestions(query)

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

    @Suppress("DEPRECATION")
    private fun searchAddressSuggestions(query: String): List<String> {
        val localQuery = if (query.contains("Stillwater", ignoreCase = true)) {
            query
        } else {
            "$query, Stillwater, Oklahoma"
        }

        return listOf(localQuery, query)
            .distinct()
            .flatMap { addressQuery ->
                Geocoder(this).getFromLocationName(
                    addressQuery,
                    MAX_ADDRESS_RESULTS,
                    STILLWATER_SOUTH,
                    STILLWATER_WEST,
                    STILLWATER_NORTH,
                    STILLWATER_EAST
                )
                    .orEmpty()
                    .mapNotNull { it.getAddressLine(0)?.trim() }
            }
            .filter { it.isNotEmpty() }
            .distinct()
            .take(MAX_ADDRESS_RESULTS)
    }

    override fun onDestroy() {
        addressSearchExecutor.shutdown()
        super.onDestroy()
    }
}
