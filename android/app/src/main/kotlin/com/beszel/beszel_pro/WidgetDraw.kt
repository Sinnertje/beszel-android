package com.beszel.beszel_pro

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface

/** Draws the ring and line pictures for the widgets (RemoteViews cannot draw by themselves). */
object WidgetDraw {

    val COLOR_OK = Color.parseColor("#3DDC84")
    val COLOR_WARN = Color.parseColor("#FFB020")
    val COLOR_BAD = Color.parseColor("#FF5252")
    val COLOR_MUTED = Color.parseColor("#6B7683")
    val COLOR_TEXT = Color.parseColor("#9AA4B2")
    val COLOR_BLUE = Color.parseColor("#448AFF")
    private val COLOR_TRACK = Color.parseColor("#26262B")

    data class Ring(val label: String, val percent: Double?, val text: String, val color: Int)

    /** Same limits as the app: green below 65, orange from 65, red from 90. */
    fun usageColor(value: Double?): Int = when {
        value == null -> COLOR_MUTED
        value >= 90 -> COLOR_BAD
        value >= 65 -> COLOR_WARN
        else -> COLOR_OK
    }

    fun tempColor(value: Double?): Int = when {
        value == null -> COLOR_MUTED
        value >= 85 -> COLOR_BAD
        value >= 70 -> COLOR_WARN
        else -> COLOR_OK
    }

    fun rings(items: List<Ring>): Bitmap {
        val cell = 240
        val height = 300
        val width = cell * items.size.coerceAtLeast(1)
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 22f
            color = COLOR_TRACK
        }
        val arc = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 22f
            strokeCap = Paint.Cap.ROUND
        }
        val value = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            textAlign = Paint.Align.CENTER
            textSize = 50f
            typeface = Typeface.DEFAULT_BOLD
        }
        val label = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = COLOR_TEXT
            textAlign = Paint.Align.CENTER
            textSize = 36f
        }

        val radius = 90f
        val cy = 115f
        items.forEachIndexed { i, item ->
            val cx = cell * i + cell / 2f
            canvas.drawCircle(cx, cy, radius, track)
            val p = item.percent
            if (p != null && p > 0) {
                arc.color = item.color
                val rect = RectF(cx - radius, cy - radius, cx + radius, cy + radius)
                canvas.drawArc(rect, -90f, (360.0 * p.coerceAtMost(100.0) / 100.0).toFloat(), false, arc)
            }
            val baseline = cy - (value.ascent() + value.descent()) / 2f
            canvas.drawText(item.text, cx, baseline, value)
            canvas.drawText(item.label, cx, 275f, label)
        }
        return bitmap
    }

    /** Line with a soft fill below it. The scale grows with the data but is at least 0-[minTop]. */
    fun lineChart(values: List<Double>, width: Int, height: Int, lineColor: Int, minTop: Double): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)

        val grid = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f
            this.color = COLOR_TRACK
        }
        for (i in 1..3) {
            val y = height * i / 4f
            canvas.drawLine(0f, y, width.toFloat(), y, grid)
        }
        if (values.size < 2) return bitmap

        val top = maxOf(minTop, (values.maxOrNull() ?: 0.0) * 1.2)
        val pad = 6f
        val usableH = height - pad * 2
        val stepX = (width - pad * 2) / (values.size - 1)
        val line = Path()
        values.forEachIndexed { i, v ->
            val x = pad + stepX * i
            val y = (pad + usableH * (1.0 - v.coerceIn(0.0, top) / top)).toFloat()
            if (i == 0) line.moveTo(x, y) else line.lineTo(x, y)
        }
        val fill = Path(line).apply {
            lineTo(pad + stepX * (values.size - 1), height.toFloat())
            lineTo(pad, height.toFloat())
            close()
        }
        val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            shader = LinearGradient(
                0f, 0f, 0f, height.toFloat(),
                Color.argb(90, Color.red(lineColor), Color.green(lineColor), Color.blue(lineColor)),
                Color.argb(0, Color.red(lineColor), Color.green(lineColor), Color.blue(lineColor)),
                Shader.TileMode.CLAMP
            )
        }
        canvas.drawPath(fill, fillPaint)
        val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 4f
            strokeJoin = Paint.Join.ROUND
            strokeCap = Paint.Cap.ROUND
            color = lineColor
        }
        canvas.drawPath(line, stroke)
        return bitmap
    }
}
