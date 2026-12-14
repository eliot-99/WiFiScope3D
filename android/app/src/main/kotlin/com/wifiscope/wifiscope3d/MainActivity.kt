package com.wifiscope.wifiscope3d

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiManager
import android.net.wifi.rtt.RangingRequest
import android.net.wifi.rtt.RangingResult
import android.net.wifi.rtt.RangingResultCallback
import android.net.wifi.rtt.WifiRttManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channel = "wifiscope/wifi"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channel)
            .setMethodCallHandler { call, result ->
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                when (call.method) {
                    "requestPermissions" -> {
                        val perms = mutableListOf(Manifest.permission.ACCESS_FINE_LOCATION)
                        if (Build.VERSION.SDK_INT >= 33) perms.add(Manifest.permission.NEARBY_WIFI_DEVICES)
                        requestPermissions(perms.toTypedArray(), 42)
                        result.success(true)
                    }
                    "hasPermissions" -> {
                        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                        val nearby = if (Build.VERSION.SDK_INT >= 33)
                            checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) == PackageManager.PERMISSION_GRANTED else true
                        result.success(fine || nearby)
                    }
                    "scan" -> {
                        try { @Suppress("DEPRECATION") wifi.startScan() } catch (e: Exception) {}
                        result.success(scanResults(wifi))
                    }
                    "connection" -> {
                        try {
                            @Suppress("DEPRECATION") val info = wifi.connectionInfo
                            result.success(mapOf(
                                "ssid" to (info.ssid?.trim('"') ?: ""),
                                "bssid" to (info.bssid ?: ""),
                                "rssi" to info.rssi,
                                "linkSpeed" to info.linkSpeed,
                                "frequency" to info.frequency
                            ))
                        } catch (e: Exception) { result.success(null) }
                    }
                    "rtt" -> {
                        if (Build.VERSION.SDK_INT < 28) { result.success(emptyList<Any>()); return@setMethodCallHandler }
                        try {
                            val rtt = getSystemService(Context.WIFI_RTT_RANGING_SERVICE) as WifiRttManager
                            if (!rtt.isAvailable) { result.success(emptyList<Any>()); return@setMethodCallHandler }
                            @Suppress("DEPRECATION") val aps = wifi.scanResults.filter { it.is80211mcResponder }.take(10)
                            if (aps.isEmpty()) { result.success(emptyList<Any>()); return@setMethodCallHandler }
                            val req = RangingRequest.Builder().apply { aps.forEach { addAccessPoint(it) } }.build()
                            rtt.startRanging(req, mainExecutor, object : RangingResultCallback() {
                                override fun onRangingResults(results: List<RangingResult>) {
                                    result.success(results.filter { it.status == RangingResult.STATUS_SUCCESS }.map {
                                        mapOf("bssid" to (it.macAddress?.toString() ?: ""),
                                              "distanceMm" to it.distanceMm,
                                              "rssi" to it.rssi)
                                    })
                                }
                                override fun onRangingFailure(code: Int) { result.success(emptyList<Any>()) }
                            })
                        } catch (e: Exception) { result.success(emptyList<Any>()) }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun scanResults(wifi: WifiManager): List<Map<String, Any>> {
        return try {
            @Suppress("DEPRECATION") wifi.scanResults.map {
                mapOf<String, Any>(
                    "ssid" to (it.SSID ?: ""),
                    "bssid" to (it.BSSID ?: ""),
                    "rssi" to it.level,
                    "frequency" to it.frequency,
                    "capabilities" to (it.capabilities ?: ""),
                    "rttResponder" to (Build.VERSION.SDK_INT >= 28 && it.is80211mcResponder)
                )
            }.sortedByDescending { it["rssi"] as Int }
        } catch (e: Exception) { emptyList() }
    }
}
