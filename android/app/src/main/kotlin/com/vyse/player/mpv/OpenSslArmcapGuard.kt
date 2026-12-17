package com.vyse.player.mpv

import android.system.Os
import android.util.Log
import java.io.File

/**
 * Android emulators on Apple M4/M5 hosts report `sve2` without `sve`. OpenSSL, statically linked into libmpv's
 * libavformat, sees SVE2 and runs `cntb` (an SVE instruction) while the library loads, so the first mpv load dies with
 * SIGILL. Setting OPENSSL_armcap makes OpenSSL take the given mask and skip its own probing.
 *
 * Only that impossible combination triggers the guard; real devices report both or neither and are left alone.
 */
object OpenSslArmcapGuard {
  private const val TAG = "OpenSslArmcapGuard"
  private const val ENV = "OPENSSL_armcap"

  // Bits from OpenSSL 4.0.3 crypto/arm_arch.h; crypto/armcap.c maps the same HWCAP features to them.
  // SVE (1 << 13) and SVE2 (1 << 14) are left out on purpose. So are CPUID and the EOR3 unroll hints, which only tune
  // speed, and TICK, which OpenSSL never enables on its own.
  private val bitsByFeature = linkedMapOf(
    "asimd" to (1 shl 0), // ARMV7_NEON
    "aes" to (1 shl 2), // ARMV8_AES
    "sha1" to (1 shl 3), // ARMV8_SHA1
    "sha2" to (1 shl 4), // ARMV8_SHA256
    "pmull" to (1 shl 5), // ARMV8_PMULL
    "sha512" to (1 shl 6), // ARMV8_SHA512
    "rng" to (1 shl 8), // ARMV8_RNG
    "sm3" to (1 shl 9), // ARMV8_SM3
    "sm4" to (1 shl 10), // ARMV8_SM4
    "sha3" to (1 shl 11), // ARMV8_SHA3
  )

  /** The first `Features` line of /proc/cpuinfo, as a set. */
  fun parseFeatures(cpuinfo: String): Set<String> =
    cpuinfo.lineSequence()
      .firstOrNull { it.substringBefore(':').trim() == "Features" }
      ?.substringAfter(':')
      ?.trim()
      ?.split(Regex("\\s+"))
      ?.filter { it.isNotEmpty() }
      ?.toSet()
      ?: emptySet()

  /** The OPENSSL_armcap value to set, or null when this CPU needs no override. */
  fun armcapFor(features: Set<String>, existing: String?): String? {
    if (existing != null) return null
    if ("sve2" !in features || "sve" in features) return null
    val mask = bitsByFeature.entries.filter { it.key in features }.fold(0) { acc, e -> acc or e.value }
    return "0x" + Integer.toHexString(mask)
  }

  /** Must run before anything loads libmpv; MainActivity calls it ahead of the Flutter engine. */
  fun apply() {
    try {
      val features = parseFeatures(File("/proc/cpuinfo").readText())
      val value = armcapFor(features, Os.getenv(ENV)) ?: return
      Os.setenv(ENV, value, true)
      Log.i(TAG, "CPU reports sve2 without sve (emulator); set $ENV=$value")
    } catch (e: Exception) {
      Log.w(TAG, "Could not check CPU features", e)
    }
  }
}
