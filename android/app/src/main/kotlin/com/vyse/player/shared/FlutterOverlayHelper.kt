package com.vyse.player.shared

import android.graphics.PixelFormat
import android.os.Build
import android.view.SurfaceView
import android.view.TextureView
import android.view.View
import android.view.ViewGroup

object FlutterOverlayHelper {

  // Returns the direct child of contentView (bringChildToFront only works on direct children), searching any depth for the surface.
  fun findFlutterContainer(contentView: ViewGroup, excludeView: View? = null): ViewGroup? {
    for (i in contentView.childCount - 1 downTo 0) {
      val child = contentView.getChildAt(i)
      if (child === excludeView || child !is ViewGroup) continue
      if (findRenderSurface(child) != null) return child
    }
    return null
  }

  private fun findRenderSurface(root: ViewGroup): View? {
    for (i in 0 until root.childCount) {
      val child = root.getChildAt(i)
      if (child is SurfaceView || child is TextureView) return child
      if (child is ViewGroup) findRenderSurface(child)?.let { return it }
    }
    return null
  }

  // Negative order sits behind the window via hole-punch; non-negative hides anything drawn on the parent canvas
  // (e.g. Media3's CanvasSubtitleOutput) beneath it.
  fun applyCompositionOrder(view: SurfaceView, order: Int) {
    if (Build.VERSION.SDK_INT >= 36) view.compositionOrder = order
  }

  fun configureFlutterZOrder(contentView: ViewGroup, container: ViewGroup, compositionOrder: Int) {
    contentView.bringChildToFront(container)
    when (val surface = findRenderSurface(container)) {
      is SurfaceView -> {
        if (Build.VERSION.SDK_INT >= 36) {
          // FlutterSurfaceView sets setZOrderOnTop(true) in its transparent-mode constructor, which would pin it to z=1.
          surface.setZOrderOnTop(false)
          surface.setZOrderMediaOverlay(false)
          surface.compositionOrder = compositionOrder
        } else {
          // Don't call setZOrderMediaOverlay here: it overwrites mSubLayer and cancels setZOrderOnTop.
          surface.setZOrderOnTop(compositionOrder > 0)
        }
        surface.holder.setFormat(PixelFormat.TRANSLUCENT)
      }
      is TextureView -> surface.isOpaque = false
    }
  }
}
