package com.vyse.player.shared

import android.os.Build

object DeviceQuirks {
  val isEWaste: Boolean
    get() = isGooglePixelDevice || isGoogleTensorDevice

  // Keeps 4K50/60 tunneled: tunneling exists for high-frame-rate 4K deadlines.
  const val MAX_UNRELIABLE_TUNNELED_FPS = 30f

  // AFTMM judders on 23.976p while tunneled (#1802, A/B-tested). Deliberately scoped to the tested model and rate class.
  fun hasUnreliableTunneledPlayback(contentFrameRate: Float): Boolean = hasUnreliableTunneledPlayback(Build.MANUFACTURER, Build.MODEL, contentFrameRate)

  internal fun hasUnreliableTunneledPlayback(
    manufacturer: String,
    model: String,
    contentFrameRate: Float
  ): Boolean = manufacturer.equals("Amazon", ignoreCase = true) &&
    model.equals("AFTMM", ignoreCase = true) &&
    contentFrameRate > 0f &&
    contentFrameRate <= MAX_UNRELIABLE_TUNNELED_FPS

  // Amlogic raises black graphics to gray in Dolby Vision, so letterbox fill shows gray (#2926); MediaTek needs the fill (#2163).
  // Amazon excluded: Fire TV Cube 3 needs opaque black too (xbmc/xbmc#22561).
  val raisesGraphicsBlackInDolbyVision: Boolean
    get() = raisesGraphicsBlackInDolbyVision(
      socManufacturer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MANUFACTURER else null,
      manufacturer = Build.MANUFACTURER
    )

  internal fun raisesGraphicsBlackInDolbyVision(socManufacturer: String?, manufacturer: String): Boolean = socManufacturer.equals("Amlogic", ignoreCase = true) &&
    !manufacturer.equals("Amazon", ignoreCase = true)

  // The video plane reaches the screen a refresh after graphics with the same PTS (#2894, HDMI-captured on Amlogic S905X4 and
  // MediaTek MT8696; not Tegra). Nothing on the device can measure it.
  fun videoPlaneLagsGraphics(isTv: Boolean): Boolean = videoPlaneLagsGraphics(
    socManufacturer = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MANUFACTURER else null,
    isTv = isTv
  )

  internal fun videoPlaneLagsGraphics(socManufacturer: String?, isTv: Boolean): Boolean = isTv &&
    (socManufacturer.equals("Amlogic", ignoreCase = true) || socManufacturer.equals("Mediatek", ignoreCase = true))

  private val isGooglePixelDevice: Boolean
    get() = (
      Build.MANUFACTURER.equals("Google", ignoreCase = true) ||
        Build.BRAND.equals("google", ignoreCase = true)
      ) &&
      Build.MODEL.contains("Pixel", ignoreCase = true)

  private val isGoogleTensorDevice: Boolean
    get() {
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
      val soc = Build.SOC_MODEL
      return soc.startsWith("Tensor", ignoreCase = true) ||
        soc.startsWith("GS", ignoreCase = true)
    }
}
