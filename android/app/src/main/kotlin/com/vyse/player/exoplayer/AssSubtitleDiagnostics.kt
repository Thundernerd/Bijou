package com.vyse.player.exoplayer

import com.vyse.libass.media.widget.AssSubtitleSurfaceView

internal object AssSubtitleDiagnostics {
  fun stats(view: AssSubtitleSurfaceView?): Array<Pair<String, Any?>> = arrayOf(
    // ASS overlay swap timing (vsync-pinned; late = past the swap-time budget)
    "subSwapCount" to view?.swapCount,
    "subLateSwaps" to view?.lateSwapCount,
    "subMaxLateMs" to view?.maxLateMs,
    // ASS libass render cost (changed renders rewrite the atlas; histogram
    // buckets: ≤10/≤25/≤42/≤84/>84 ms)
    "subRenderCount" to view?.renderCount,
    "subChangedRenders" to view?.changedRenderCount,
    "subOverflows" to view?.overflowCount,
    "subLibassLastMs" to view?.lastLibassMs,
    "subLibassMaxMs" to view?.maxLibassMs,
    "subLibassHist" to view?.libassMsHistogram,
    // ASS render-ahead: hits = served from a pre-rendered frame (GL-only path);
    // minLead ≥ 0 means changed content reached the queue before the video
    // frame's vsync — the frame-perfection signal.
    "subSpecHits" to view?.specHits,
    "subSpecMisses" to view?.specMisses,
    "subSpecSkips" to view?.specSkips,
    "subPrefetches" to view?.prefetchCount,
    "subBlankClears" to view?.blankClearCount,
    "subCoalesced" to view?.coalescedRequestCount,
    "subStaleGeneration" to view?.staleGenerationCount,
    "subSupersededBeforeSwap" to view?.supersededBeforeSwapCount,
    "subStaleBeforeSwap" to view?.staleBeforeSwapCount,
    "subMinLeadMs" to view?.minLeadChangedMs,
    "subPhaseLeadMs" to view?.phaseLeadMs,
    "subLastLeadMs" to view?.lastSwapLeadMs,
    "subLastHeadroomMs" to view?.lastSwapHeadroomMs,
    "subLastSleepMs" to view?.lastScheduledSleepMs,
    // Actual on-screen present time vs the video frame's release target (ground
    // truth for frame-perfection; null/false on emulator + pre-29 devices).
    "subPresentTimingEnabled" to view?.presentTimingEnabled,
    "subPresentSource" to view?.presentSource,
    "subPresentErrMs" to view?.lastPresentErrorMs,
    "subWorstPresentErrMs" to view?.worstPresentErrorMs,
    "subPresentMeasured" to view?.presentMeasuredCount,
    "subPresentInvalid" to view?.presentInvalidCount,
    "subPresentDropped" to view?.presentDroppedCount,
    "subPresentErrHist" to view?.presentErrorHistogram
  )

  fun syncLine(view: AssSubtitleSurfaceView, frames: Long, videoLatencyUs: Long): String =
    "frames=$frames swaps=${view.swapCount} late=${view.lateSwapCount} " +
      "phaseLeadMs=${view.phaseLeadMs} swapLeadMs=${view.swapLeadMs} frameOffMs=${videoLatencyUs / 1000} sleepMs=${view.lastScheduledSleepMs} " +
      "headroomMs=${view.lastSwapHeadroomMs} leadMs=${view.lastSwapLeadMs} " +
      "minLeadMs=${view.minLeadChangedMs?.toString() ?: "n/a"} " +
      "present=${view.presentSource} " +
      "presentErrMs=${view.lastPresentErrorMs?.toString() ?: "n/a"} " +
      "worstPresentMs=${view.worstPresentErrorMs?.toString() ?: "n/a"} " +
      "presentHist=${view.presentErrorHistogram.joinToString(",")} " +
      "presentMeasured=${view.presentMeasuredCount} " +
      "presentInvalid=${view.presentInvalidCount} presentDropped=${view.presentDroppedCount} " +
      "render=${view.changedRenderCount}/${view.renderCount} " +
      "libassMs=${view.lastLibassMs}/${view.maxLibassMs} libassHist=${view.libassMsHistogram.joinToString(",")} " +
      "spec=${view.specHits}/${view.specMisses}/${view.specSkips} " +
      "prefetch=${view.prefetchCount} blankClears=${view.blankClearCount} " +
      "coalesced=${view.coalescedRequestCount} stale=${view.staleGenerationCount}/${view.staleBeforeSwapCount} " +
      "superseded=${view.supersededBeforeSwapCount}"
}
