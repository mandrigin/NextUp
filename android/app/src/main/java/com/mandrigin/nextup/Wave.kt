package com.mandrigin.nextup

import android.graphics.Canvas
import android.graphics.Paint
import kotlin.math.*

/** Shared by the Compose hero and the launcher's RemoteViews background. */
fun drawWave(canvas: Canvas, width: Float, height: Float, color: Int) {
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = color }
    val step = width / 100f
    for (column in 56..101) {
        val x = column * step
        val p = (column - 36f) / 64f
        val strength = ((column - 56f) / 33f).coerceIn(0f, 1f).pow(1.6f)
        for (row in 0..19) {
            val t = row / 19f
            val center = .51f + .18f * sin(6.6f * p - 2.75f + t * 1.06f)
            val y = center + (t - .5f) * (.49f + .034f * sin(6f * p))
            val curve = sin(t * PI.toFloat()).coerceAtLeast(0f)
            paint.alpha = (210 * strength * (.04f + .96f * curve.pow(1.28f))).toInt()
            canvas.drawCircle(x + .45f * step * sin(5*p + 4*t), height * y,
                step * (.16f + .16f * strength * curve), paint)
        }
    }
}
