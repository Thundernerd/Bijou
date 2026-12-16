package com.vyse.player

import android.content.Context

internal enum class FlutterRenderer(
  val diagnosticName: String,
  val shellArgument: String?
) {
  SKIA("Skia", "--enable-impeller=false"),
  IMPELLER("Impeller", null)
}

internal object FlutterRendererPolicy {
  private const val ANDROID_12_API = 31

  fun select(
    isEWaste: Boolean,
    manufacturer: String,
    isAndroidTv: Boolean,
    sdkInt: Int,
    supportsVulkan11: Boolean,
    is64Bit: Boolean
  ): FlutterRenderer {
    if (isEWaste) return FlutterRenderer.SKIA
    if (manufacturer.equals("NVIDIA", ignoreCase = true)) return FlutterRenderer.SKIA
    if (manufacturer.equals("Huawei", ignoreCase = true) ||
      manufacturer.equals("HONOR", ignoreCase = true)
    ) {
      return FlutterRenderer.SKIA
    }
    // Without Vulkan 1.1, Impeller can only fall back to its GLES backend. The engine's own
    // guard keys on API level, which custom ROMs defeat: LineageOS 21 reports API 34 on a
    // Nexus 7 (2013) still running the 2016 Adreno 320 driver, whose shader compiler crashes
    // the raster thread on Impeller's GLES shaders at launch (#2948, flutter/flutter#164906).
    if (!supportsVulkan11) return FlutterRenderer.SKIA
    if (!isAndroidTv) return FlutterRenderer.IMPELLER
    if (sdkInt < ANDROID_12_API || manufacturer.equals("Amazon", ignoreCase = true)) {
      return FlutterRenderer.SKIA
    }

    // 32-bit Android TV SoCs are the low-memory / low-throughput class. Skia avoids
    // Impeller/Vulkan's substantially higher raster cost on these devices.
    if (!is64Bit) return FlutterRenderer.SKIA

    return FlutterRenderer.IMPELLER
  }
}

// A manual renderer that can't start would lock the user out of Settings, so it is dropped after
// two starts that never reached [confirm].
internal object RendererChoice {
  private const val SETTINGS = "FlutterSharedPreferences"
  private const val KEY = "flutter.device.renderer"
  private const val GUARD = "vyse_renderer"
  private const val UNCONFIRMED = "unconfirmedStarts"
  private const val MOST_UNCONFIRMED = 2

  fun resolve(context: Context, automatic: FlutterRenderer): FlutterRenderer {
    val settings = context.getSharedPreferences(SETTINGS, Context.MODE_PRIVATE)
    val chosen = when (runCatching { settings.getString(KEY, "") }.getOrNull()) {
      "skia" -> FlutterRenderer.SKIA
      "impeller" -> FlutterRenderer.IMPELLER
      else -> null
    }
    if (chosen == null || chosen == automatic) return automatic
    val guard = context.getSharedPreferences(GUARD, Context.MODE_PRIVATE)
    val unconfirmed = guard.getInt(UNCONFIRMED, 0)
    if (unconfirmed >= MOST_UNCONFIRMED) {
      settings.edit().remove(KEY).commit()
      guard.edit().putInt(UNCONFIRMED, 0).commit()
      return automatic
    }
    guard.edit().putInt(UNCONFIRMED, unconfirmed + 1).commit()
    return chosen
  }

  fun confirm(context: Context) {
    context.getSharedPreferences(GUARD, Context.MODE_PRIVATE).edit().putInt(UNCONFIRMED, 0).apply()
  }
}
