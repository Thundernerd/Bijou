package com.vyse.player

// No-op stand-in: upstream invalidates Sentry's native-library cache here; there is no Sentry.
internal object NativeModuleCache {
  fun invalidate() {}
}
