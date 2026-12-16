package com.vyse.player.exoplayer

import android.content.Context
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.datasource.cronet.CronetDataSource
import java.util.concurrent.Executors
import org.chromium.net.CronetEngine
import org.chromium.net.CronetProvider

@OptIn(UnstableApi::class)
internal object ExoHttpStack {
  private const val TAG = "ExoPlayerCore"

  @Volatile private var cronetEngine: CronetEngine? = null

  @Volatile private var cronetUnavailable = false
  private fun getCronetEngine(context: Context): CronetEngine? {
    cronetEngine?.let { return it }
    if (cronetUnavailable) return null
    return synchronized(this) {
      cronetEngine?.let { return@synchronized it }
      if (cronetUnavailable) return@synchronized null

      val providers = try {
        CronetProvider.getAllProviders(context.applicationContext)
          .filter { it.isEnabled && it.name != CronetProvider.PROVIDER_NAME_FALLBACK }
          .sortedBy { if (it.name == CronetProvider.PROVIDER_NAME_APP_PACKAGED) 0 else 1 }
      } catch (t: Throwable) {
        Log.w(TAG, "Cronet provider discovery failed", t)
        cronetUnavailable = true
        return@synchronized null
      }

      for (provider in providers) {
        try {
          return@synchronized provider.createBuilder()
            .enableHttp2(true)
            .enableQuic(true)
            .build()
            .also { cronetEngine = it }
        } catch (t: Throwable) {
          Log.w(TAG, "Cronet provider ${provider.name} failed", t)
        }
      }

      cronetUnavailable = true
      null
    }
  }
  private val cronetExecutor by lazy { Executors.newSingleThreadExecutor() }

  fun build(context: Context): Pair<String, EncryptedDnsHttpFactory> {
    // Prefer Cronet for HTTP/2 multiplexing; fall back when a device's provider crashes during init.
    val cronetEngine = getCronetEngine(context)
    val dataSourceLabel: String
    val httpFactory: HttpDataSource.Factory
    if (cronetEngine != null) {
      dataSourceLabel = "Cronet"
      httpFactory = CronetDataSource.Factory(cronetEngine, cronetExecutor)
        .setConnectionTimeoutMs(15_000)
        .setReadTimeoutMs(10_000)
    } else {
      dataSourceLabel = "DefaultHttp"
      httpFactory = DefaultHttpDataSource.Factory()
        .setConnectTimeoutMs(15_000)
        .setReadTimeoutMs(10_000)
        // Stream hosts and TV providers redirect between http and https.
        .setAllowCrossProtocolRedirects(true)
    }
    // Direct video file requests go over plain HTTP/1.1, as mpv fetches them (DirectFileHttpFactory).
    val routedFactory: HttpDataSource.Factory = if (cronetEngine != null) {
      DirectFileHttpFactory(
        cronet = httpFactory,
        plain = DefaultHttpDataSource.Factory()
          .setConnectTimeoutMs(15_000)
          .setReadTimeoutMs(10_000)
          .setAllowCrossProtocolRedirects(true)
      )
    } else {
      httpFactory
    }
    return dataSourceLabel to EncryptedDnsHttpFactory(routedFactory)
  }

  fun label(factory: HttpDataSource.Factory?): String = when (factory) {
    is EncryptedDnsHttpFactory -> factory.label
    is DirectFileHttpFactory -> factory.label
    is CronetDataSource.Factory -> "Cronet"
    else -> "HTTP/1.1"
  }
}
