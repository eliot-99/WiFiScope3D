package com.wifiscope.wifiscope3d

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.net.wifi.WifiManager
import android.net.wifi.rtt.RangingRequest
import android.net.wifi.rtt.RangingResult
import android.net.wifi.rtt.RangingResultCallback
import android.net.wifi.rtt.WifiRttManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

// WiFiScope 3D v1.1 — native Kotlin rebuild (no Flutter, no AndroidX).
// Same package + signing key as the Flutter build, so it updates in place.

val BG = Color.parseColor("#050807")
val PANEL = Color.parseColor("#0B100E")
val LINE = Color.parseColor("#29332F")
val NEON = Color.parseColor("#39FF6A")
val CYAN = Color.parseColor("#22D3EE")
val PINK = Color.parseColor("#FF4D8D")
val YELLOW = Color.parseColor("#FFD23F")
val TEXT = Color.parseColor("#FAFBF7")
val MUTED = Color.parseColor("#9FB3A8")

class Ap(val ssid: String, val bssid: String, val rssi: Int, val freq: Int,
         val caps: String, val rtt: Boolean) {
    var rttMeters: Double? = null
    val band get() = if (freq >= 5000) "5 GHz" else "2.4 GHz"
    val channel get() = if (freq >= 5000) (freq - 5000) / 5 else (freq - 2407) / 5
    val estMeters: Double get() {
        val v = (27.55 - 20 * log10(freq.toDouble()) + abs(rssi)) / 20
        return 10.0.pow(v).coerceIn(0.3, 120.0)
    }
}

class Sample(val x: Double, val y: Double, val rssi: Int)
class Block(val name: String, val x: Double, val y: Double, val w: Double, val h: Double,
            val height: Double, val atten: Double, val color: Int)
class WallSeg(val x1: Double, val y1: Double, val x2: Double, val y2: Double, val atten: Double)

fun segCross(ax: Double, ay: Double, bx: Double, by: Double,
             cx: Double, cy: Double, dx: Double, dy: Double): Double {
    fun d(px: Double, py: Double, qx: Double, qy: Double, rx: Double, ry: Double) =
        (qx - px) * (ry - py) - (qy - py) * (rx - px)
    val d1 = d(cx, cy, dx, dy, ax, ay); val d2 = d(cx, cy, dx, dy, bx, by)
    val d3 = d(ax, ay, bx, by, cx, cy); val d4 = d(ax, ay, bx, by, dx, dy)
    return if ((d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)) 1.0 else 0.0
}

class RoomModel {
    var widthM = 6.0; var depthM = 4.5; val heightM = 3.0
    var routerX = 0.18; var routerY = 0.22
    var walls = listOf<WallSeg>()
    var blocks = listOf<Block>()
    val samples = mutableListOf<Sample>()

    fun preset(name: String) {
        when (name) {
            "Bedroom" -> {
                widthM = 4.5; depthM = 3.6
                blocks = listOf(
                    Block("Bed", .55, .55, .38, .38, .55, 3.0, Color.parseColor("#3B5BDB")),
                    Block("Wardrobe", .04, .62, .18, .34, 2.1, 6.0, Color.parseColor("#8D6E63")),
                    Block("TV", .78, .06, .18, .07, 1.1, 2.0, Color.parseColor("#212529")),
                    Block("Table", .06, .08, .2, .14, .75, 1.5, Color.parseColor("#A1887F")))
                walls = listOf(WallSeg(.48, 0.0, .48, .42, 12.0))
            }
            "Living" -> {
                widthM = 6.5; depthM = 4.5
                blocks = listOf(
                    Block("Sofa", .58, .6, .36, .2, .85, 3.0, Color.parseColor("#2F9E44")),
                    Block("TV Unit", .6, .05, .34, .1, .6, 2.5, Color.parseColor("#343A40")),
                    Block("Fridge", .03, .78, .13, .16, 1.8, 10.0, Color.parseColor("#ADB5BD")),
                    Block("Dining", .08, .35, .26, .2, .78, 1.5, Color.parseColor("#B08968")),
                    Block("Shelf", .9, .3, .07, .4, 1.9, 5.0, Color.parseColor("#795548")))
                walls = listOf(WallSeg(.45, .45, .45, 1.0, 12.0), WallSeg(.45, .45, .72, .45, 12.0))
            }
            else -> {
                widthM = 8.0; depthM = 6.0
                blocks = listOf(
                    Block("Desk", .08, .1, .24, .14, .76, 1.5, Color.parseColor("#4DABF7")),
                    Block("Desk", .08, .42, .24, .14, .76, 1.5, Color.parseColor("#4DABF7")),
                    Block("Desk", .62, .1, .24, .14, .76, 1.5, Color.parseColor("#4DABF7")),
                    Block("Server", .88, .7, .09, .24, 2.0, 12.0, Color.parseColor("#212529")),
                    Block("Sofa", .4, .78, .3, .14, .85, 3.0, Color.parseColor("#2F9E44")))
                walls = listOf(WallSeg(.5, 0.0, .5, .62, 14.0))
            }
        }
    }

    fun predict(x: Double, y: Double, zM: Double, txRssiAt1m: Int): Double {
        val dx = (x - routerX) * widthM; val dy = (y - routerY) * depthM
        val dz = zM - 1.4
        val dist = max(0.4, sqrt(dx * dx + dy * dy + dz * dz))
        var rssi = txRssiAt1m - 30 * log10(dist)
        for (w in walls) rssi -= w.atten * segCross(routerX, routerY, x, y, w.x1, w.y1, w.x2, w.y2)
        for (b in blocks) {
            val steps = 24
            for (i in 1 until steps) {
                val t = i.toDouble() / steps
                val px = routerX + (x - routerX) * t
                val py = routerY + (y - routerY) * t
                if (px >= b.x && px <= b.x + b.w && py >= b.y && py <= b.y + b.h && zM < b.height) {
                    rssi -= b.atten; break
                }
            }
        }
        return rssi
    }

    fun field(x: Double, y: Double, zM: Double, tx: Int): Double {
        val base = predict(x, y, zM, tx)
        if (samples.isEmpty()) return base
        var wSum = 0.0; var rSum = 0.0; var nearest = 99.0
        for (s in samples) {
            val d = sqrt(((x - s.x) * widthM).pow(2) + ((y - s.y) * depthM).pow(2))
            nearest = min(nearest, d)
            val w = 1 / ((d + 0.15) * (d + 0.15))
            wSum += w; rSum += w * (s.rssi - predict(s.x, s.y, 1.2, tx))
        }
        val corr = (rSum / wSum).coerceIn(-25.0, 25.0)
        return base + corr * exp(-nearest / 3.5)
    }
}

fun lerpColor(a: Int, b: Int, t: Double): Int {
    val tt = t.coerceIn(0.0, 1.0)
    return Color.rgb(
        (Color.red(a) + (Color.red(b) - Color.red(a)) * tt).toInt(),
        (Color.green(a) + (Color.green(b) - Color.green(a)) * tt).toInt(),
        (Color.blue(a) + (Color.blue(b) - Color.blue(a)) * tt).toInt())
}

fun rssiColor(rssi: Double): Int {
    val t = ((rssi + 85) / 45).coerceIn(0.0, 1.0)
    return when {
        t > 0.72 -> lerpColor(CYAN, NEON, (t - .72) / .28)
        t > 0.42 -> lerpColor(YELLOW, CYAN, (t - .42) / .30)
        else -> lerpColor(Color.parseColor("#FF2222"), YELLOW, t / .42)
    }
}

fun withAlpha(c: Int, a: Double) = Color.argb((a * 255).toInt(), Color.red(c), Color.green(c), Color.blue(c))

// ---------- 3D scene view ----------
class SceneView(ctx: Context, val room: RoomModel) : View(ctx) {
    var yaw = -0.65; var pitch = 0.92; var zoom = 1.0
    var volume = true; var autoRotate = true
    var routerLabel = "Router"
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private var lastX = 0f; private var lastY = 0f
    private val scaleDetector = ScaleGestureDetector(ctx, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(d: ScaleGestureDetector): Boolean {
            zoom = (zoom * d.scaleFactor).coerceIn(0.55, 2.4); invalidate(); return true
        }
    })

    override fun onTouchEvent(e: MotionEvent): Boolean {
        scaleDetector.onTouchEvent(e)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> { lastX = e.x; lastY = e.y }
            MotionEvent.ACTION_MOVE -> if (e.pointerCount == 1) {
                yaw += (e.x - lastX) * 0.008
                pitch = (pitch + (e.y - lastY) * 0.006).coerceIn(0.25, 1.45)
                lastX = e.x; lastY = e.y; invalidate()
            }
        }
        return true
    }

    private fun proj(x: Double, y: Double, z: Double, cx: Float, cy: Float, scale: Double): FloatArray {
        val mx = (x - .5) * room.widthM; val my = (y - .5) * room.depthM
        val rx = mx * cos(yaw) - my * sin(yaw)
        val ry = mx * sin(yaw) + my * cos(yaw)
        val sy = ry * cos(pitch) - z * sin(pitch)
        val depth = ry * sin(pitch) + z * cos(pitch)
        val persp = 14 / (14 + depth)
        return floatArrayOf((cx + rx * scale * persp).toFloat(), (cy + sy * scale * persp).toFloat())
    }
    private fun depthOf(x: Double, y: Double) =
        (x - .5) * room.widthM * sin(yaw) + (y - .5) * room.depthM * cos(yaw)

    private fun label(c: Canvas, t: String, x: Float, y: Float, size: Float, color: Int, bold: Boolean = false) {
        textPaint.textSize = size * resources.displayMetrics.density
        textPaint.color = color
        textPaint.typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        textPaint.setShadowLayer(4f, 0f, 0f, Color.BLACK)
        c.drawText(t, x, y, textPaint)
        textPaint.clearShadowLayer()
    }

    override fun onDraw(c: Canvas) {
        super.onDraw(c)
        c.drawColor(BG)
        val cx = width / 2f; val cy = height * 0.54f
        val scale = min(width, height) * 0.115 * zoom
        val time = System.currentTimeMillis() / 1000.0
        paint.style = Paint.Style.FILL

        // Heatmap floor
        val nx = 26; val ny = 20
        data class Tile(val d: Double, val pts: Array<FloatArray>, val col: Int)
        val tiles = mutableListOf<Tile>()
        for (i in 0 until nx) for (j in 0 until ny) {
            val x0 = i.toDouble() / nx; val x1 = (i + 1).toDouble() / nx
            val y0 = j.toDouble() / ny; val y1 = (j + 1).toDouble() / ny
            val rssi = room.field((x0 + x1) / 2, (y0 + y1) / 2, 1.2, -30)
            tiles.add(Tile(depthOf((x0 + x1) / 2, (y0 + y1) / 2),
                arrayOf(proj(x0, y0, 0.0, cx, cy, scale), proj(x1, y0, 0.0, cx, cy, scale),
                        proj(x1, y1, 0.0, cx, cy, scale), proj(x0, y1, 0.0, cx, cy, scale)),
                withAlpha(rssiColor(rssi), 0.82)))
        }
        val path = Path()
        for (t in tiles.sortedBy { it.d }) {
            path.reset()
            path.moveTo(t.pts[0][0], t.pts[0][1])
            for (k in 1..3) path.lineTo(t.pts[k][0], t.pts[k][1])
            path.close()
            paint.color = t.col; c.drawPath(path, paint)
        }

        // Volume point cloud
        if (volume) {
            data class Pt(val d: Double, val p: FloatArray, val col: Int, val r: Float)
            val pts = mutableListOf<Pt>()
            for (z in listOf(0.7, 1.5, 2.3)) for (i in 0 until 16) for (j in 0 until 12) {
                val x = (i + .5) / 16; val y = (j + .5) / 12
                val rssi = room.field(x, y, z, -30)
                if (rssi < -82) continue
                pts.add(Pt(depthOf(x, y), proj(x, y, z, cx, cy, scale),
                    withAlpha(rssiColor(rssi), 0.34), (2.2 + (rssi + 85) / 22).toFloat()))
            }
            for (p in pts.sortedBy { it.d }) { paint.color = p.col; c.drawCircle(p.p[0], p.p[1], p.r, paint) }
        }

        // Walls
        for (w in room.walls) {
            val a = proj(w.x1, w.y1, 0.0, cx, cy, scale); val b = proj(w.x2, w.y2, 0.0, cx, cy, scale)
            val a2 = proj(w.x1, w.y1, room.heightM, cx, cy, scale); val b2 = proj(w.x2, w.y2, room.heightM, cx, cy, scale)
            path.reset(); path.moveTo(a[0], a[1]); path.lineTo(b[0], b[1]); path.lineTo(b2[0], b2[1]); path.lineTo(a2[0], a2[1]); path.close()
            paint.style = Paint.Style.FILL; paint.color = withAlpha(Color.WHITE, 0.13); c.drawPath(path, paint)
            paint.style = Paint.Style.STROKE; paint.strokeWidth = 1f; paint.color = withAlpha(Color.WHITE, 0.35); c.drawPath(path, paint)
        }

        // Furniture
        paint.style = Paint.Style.FILL
        for (b in room.blocks.sortedBy { depthOf(it.x + it.w / 2, it.y + it.h / 2) }) {
            val corners = listOf(
                doubleArrayOf(b.x, b.y), doubleArrayOf(b.x + b.w, b.y),
                doubleArrayOf(b.x + b.w, b.y + b.h), doubleArrayOf(b.x, b.y + b.h))
            val top = corners.map { proj(it[0], it[1], b.height, cx, cy, scale) }
            val bot = corners.map { proj(it[0], it[1], 0.0, cx, cy, scale) }
            for (i in 0..3) {
                val j = (i + 1) % 4
                path.reset(); path.moveTo(bot[i][0], bot[i][1]); path.lineTo(bot[j][0], bot[j][1])
                path.lineTo(top[j][0], top[j][1]); path.lineTo(top[i][0], top[i][1]); path.close()
                paint.color = withAlpha(b.color, 0.55); c.drawPath(path, paint)
            }
            path.reset(); path.moveTo(top[0][0], top[0][1])
            for (i in 1..3) path.lineTo(top[i][0], top[i][1])
            path.close()
            paint.color = withAlpha(b.color, 0.85); c.drawPath(path, paint)
            label(c, b.name, (top[0][0] + top[2][0]) / 2, (top[0][1] + top[2][1]) / 2, 9f, withAlpha(Color.WHITE, 0.7))
        }

        // Room frame
        paint.style = Paint.Style.STROKE
        val frame = listOf(doubleArrayOf(0.0, 0.0), doubleArrayOf(1.0, 0.0), doubleArrayOf(1.0, 1.0), doubleArrayOf(0.0, 1.0))
        for (i in 0..3) {
            val j = (i + 1) % 4
            val a = proj(frame[i][0], frame[i][1], 0.0, cx, cy, scale)
            val b = proj(frame[j][0], frame[j][1], 0.0, cx, cy, scale)
            paint.color = withAlpha(CYAN, 0.5); paint.strokeWidth = 1.4f; c.drawLine(a[0], a[1], b[0], b[1], paint)
            val t = proj(frame[i][0], frame[i][1], room.heightM, cx, cy, scale)
            paint.color = withAlpha(CYAN, 0.28); paint.strokeWidth = 1f; c.drawLine(a[0], a[1], t[0], t[1], paint)
        }

        // Router + animated rings
        val rp = proj(room.routerX, room.routerY, 1.4, cx, cy, scale)
        for (k in 0..2) {
            val phase = ((time * 0.45) + k / 3.0) % 1.0
            paint.style = Paint.Style.STROKE; paint.strokeWidth = 2f
            paint.color = withAlpha(NEON, 0.5 * (1 - phase))
            c.drawCircle(rp[0], rp[1], (14 + phase * 90).toFloat(), paint)
        }
        paint.style = Paint.Style.FILL; paint.color = NEON; c.drawCircle(rp[0], rp[1], 7f, paint)
        paint.style = Paint.Style.STROKE; paint.strokeWidth = 2f; c.drawCircle(rp[0], rp[1], 12f, paint)
        label(c, routerLabel, rp[0], rp[1] - 20f, 11f, NEON, bold = true)

        // Samples
        for (s in room.samples) {
            val p = proj(s.x, s.y, 1.2, cx, cy, scale)
            paint.style = Paint.Style.FILL; paint.color = Color.WHITE; c.drawCircle(p[0], p[1], 5f, paint)
            paint.style = Paint.Style.STROKE; paint.strokeWidth = 2f
            paint.color = rssiColor(s.rssi.toDouble()); c.drawCircle(p[0], p[1], 5f, paint)
            label(c, "${s.rssi}", p[0], p[1] - 13f, 9f, Color.WHITE)
        }
        if (autoRotate) { yaw += 0.0035; postInvalidateDelayed(33) }
    }
}

// ---------- Floor plan view ----------
class FloorView(ctx: Context, val room: RoomModel, val onSample: (Double, Double) -> Unit) : View(ctx) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val textPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.CENTER }
    private var draggingRouter = false

    override fun onTouchEvent(e: MotionEvent): Boolean {
        val rx = e.x / width; val ry = e.y / height
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                val d = sqrt((rx - room.routerX).pow(2) + (ry - room.routerY).pow(2))
                draggingRouter = d < 0.12
                if (!draggingRouter && d > 0.07) onSample(rx.toDouble().coerceIn(0.0, 1.0), ry.toDouble().coerceIn(0.0, 1.0))
            }
            MotionEvent.ACTION_MOVE -> if (draggingRouter) {
                room.routerX = rx.toDouble().coerceIn(.03, .97)
                room.routerY = ry.toDouble().coerceIn(.03, .97)
                invalidate()
            }
            MotionEvent.ACTION_UP -> draggingRouter = false
        }
        return true
    }

    override fun onDraw(c: Canvas) {
        super.onDraw(c)
        paint.style = Paint.Style.FILL
        val nx = 30; val ny = 22
        for (i in 0 until nx) for (j in 0 until ny) {
            val rssi = room.field((i + .5) / nx, (j + .5) / ny, 1.2, -30)
            paint.color = withAlpha(rssiColor(rssi), 0.75)
            c.drawRect(i * width.toFloat() / nx, j * height.toFloat() / ny,
                (i + 1) * width.toFloat() / nx + 1, (j + 1) * height.toFloat() / ny + 1, paint)
        }
        for (b in room.blocks) {
            val r = RectF((b.x * width).toFloat(), (b.y * height).toFloat(),
                ((b.x + b.w) * width).toFloat(), ((b.y + b.h) * height).toFloat())
            paint.color = withAlpha(b.color, 0.9); c.drawRect(r, paint)
            paint.style = Paint.Style.STROKE; paint.color = withAlpha(Color.WHITE, 0.54); paint.strokeWidth = 1f
            c.drawRect(r, paint); paint.style = Paint.Style.FILL
            textPaint.textSize = 10f * resources.displayMetrics.density; textPaint.color = Color.WHITE
            c.drawText(b.name, r.centerX(), r.centerY(), textPaint)
        }
        paint.style = Paint.Style.STROKE; paint.strokeCap = Paint.Cap.ROUND
        for (w in room.walls) {
            paint.color = Color.WHITE; paint.strokeWidth = 5f
            c.drawLine((w.x1 * width).toFloat(), (w.y1 * height).toFloat(),
                (w.x2 * width).toFloat(), (w.y2 * height).toFloat(), paint)
        }
        paint.color = Color.WHITE; paint.strokeWidth = 3f
        c.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
        val rpX = (room.routerX * width).toFloat(); val rpY = (room.routerY * height).toFloat()
        paint.style = Paint.Style.FILL; paint.color = BG; c.drawCircle(rpX, rpY, 13f, paint)
        paint.style = Paint.Style.STROKE; paint.color = NEON; paint.strokeWidth = 2.5f
        c.drawCircle(rpX, rpY, 13f, paint)
        textPaint.textSize = 13f * resources.displayMetrics.density; textPaint.color = NEON
        textPaint.typeface = Typeface.DEFAULT_BOLD
        c.drawText("R", rpX, rpY + 5f, textPaint)
        textPaint.typeface = Typeface.DEFAULT
        for (s in room.samples) {
            paint.style = Paint.Style.FILL; paint.color = Color.WHITE
            c.drawCircle((s.x * width).toFloat(), (s.y * height).toFloat(), 6f, paint)
            paint.style = Paint.Style.STROKE; paint.color = Color.BLACK; paint.strokeWidth = 1.5f
            c.drawCircle((s.x * width).toFloat(), (s.y * height).toFloat(), 6f, paint)
        }
    }
}

// ---------- Main activity ----------
class MainActivity : Activity() {
    private val room = RoomModel().apply { preset("Living") }
    private var aps = listOf<Ap>()
    private var selected: Ap? = null
    private var connSsid = ""; private var connRssi = 0; private var connSpeed = 0
    private var perm = false; private var scanning = false
    private var tab = 0
    private var presetName = "Living"
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var scene: SceneView
    private lateinit var floor: FloorView
    private lateinit var content: FrameLayout
    private lateinit var subtitle: TextView
    private lateinit var apScroll: ScrollView
    private lateinit var apList: LinearLayout
    private lateinit var navLabels: List<TextView>
    private lateinit var rotateChip: TextView
    private lateinit var volumeChip: TextView
    private lateinit var sampleCount: TextView
    private lateinit var permBanner: View
    private lateinit var floorInfo: TextView
    private val wifi: WifiManager get() = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()
    private fun tv(text: String, size: Float, color: Int, bold: Boolean = false) = TextView(this).apply {
        this.text = text; textSize = size; setTextColor(color)
        if (bold) typeface = Typeface.DEFAULT_BOLD
    }
    private fun chip(label: String, active: Boolean, onTap: () -> Unit) = tv(label, 12.5f, if (active) NEON else MUTED).apply {
        setPadding(dp(12), dp(8), dp(12), dp(8)); gravity = Gravity.CENTER
        background = chipBg(active)
        setOnClickListener { onTap() }
    }
    private fun chipBg(active: Boolean) = android.graphics.drawable.GradientDrawable().apply {
        cornerRadius = dp(20).toFloat()
        setColor(if (active) withAlpha(NEON, 0.16) else PANEL)
        setStroke(dp(1), if (active) NEON else LINE)
    }
    private fun refreshChip(c: TextView, label: String, active: Boolean) {
        c.text = label; c.setTextColor(if (active) NEON else MUTED); c.background = chipBg(active)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        scene = SceneView(this, room)
        floor = FloorView(this, room) { x, y -> addSample(x, y) }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setBackgroundColor(BG)
        }
        // Header
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(10), dp(8), dp(8))
        }
        header.addView(tv("≋", 26f, NEON, bold = true))
        val titles = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        titles.addView(tv("WiFiScope 3D", 19f, TEXT, bold = true))
        subtitle = tv("Scanning…", 12f, MUTED).apply { maxLines = 1; ellipsize = android.text.TextUtils.TruncateAt.END }
        titles.addView(subtitle)
        header.addView(titles, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        header.addView(tv("ⓘ", 22f, CYAN).apply {
            setPadding(dp(10), dp(6), dp(10), dp(6)); setOnClickListener { showInfo() }
        })
        header.addView(tv("⟳", 24f, NEON).apply {
            setPadding(dp(10), dp(6), dp(10), dp(6)); setOnClickListener { refresh() }
        })
        root.addView(header)
        root.addView(View(this).apply { setBackgroundColor(LINE) },
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(1)))

        content = FrameLayout(this)
        root.addView(content, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))

        // Bottom nav
        root.addView(View(this).apply { setBackgroundColor(LINE) },
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(1)))
        val nav = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        navLabels = listOf("◈ 3D Field", "▦ Floor + Walk", "≋ APs").mapIndexed { i, label ->
            tv(label, 12f, if (i == 0) NEON else MUTED, bold = true).apply {
                gravity = Gravity.CENTER; setPadding(dp(8), dp(14), dp(8), dp(14))
                setOnClickListener { showTab(i) }
                nav.addView(this, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            }
        }
        root.addView(nav)
        setContentView(root)

        buildTabs()
        showTab(0)
        perm = hasPerms()
        if (!perm) requestPerms()
        refresh()
        handler.postDelayed(object : Runnable {
            override fun run() { refresh(); handler.postDelayed(this, 4000) }
        }, 4000)
    }

    private fun buildTabs() {
        // Tab 0: 3D
        val tab0 = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; tag = "tab0" }
        tab0.addView(scene, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        // Legend
        val legend = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(16), dp(4), dp(16), dp(4))
        }
        legend.addView(tv("-85", 11f, MUTED))
        legend.addView(View(this).apply {
            background = android.graphics.drawable.GradientDrawable(
                android.graphics.drawable.GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(Color.parseColor("#FF2222"), YELLOW, CYAN, NEON)).apply { cornerRadius = dp(4).toFloat() }
        }, LinearLayout.LayoutParams(0, dp(8), 1f).apply { setMargins(dp(6), 0, dp(6), 0) })
        legend.addView(tv("-40 dBm", 11f, MUTED))
        legend.addView(tv("  red = dead", 11f, PINK))
        tab0.addView(legend)
        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(6), dp(12), dp(6))
        }
        rotateChip = chip("❚❚ Rotate", true) {
            scene.autoRotate = !scene.autoRotate
            refreshChip(rotateChip, if (scene.autoRotate) "❚❚ Rotate" else "▶ Rotate", scene.autoRotate)
            scene.invalidate()
        }
        volumeChip = chip("▤ Volume", true) {
            scene.volume = !scene.volume
            refreshChip(volumeChip, "▤ Volume", scene.volume); scene.invalidate()
        }
        controls.addView(rotateChip)
        controls.addView(volumeChip, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { setMargins(dp(8), 0, 0, 0) })
        controls.addView(chip("◎ Reset", false) {
            scene.yaw = -0.65; scene.pitch = 0.92; scene.zoom = 1.0; scene.invalidate()
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { setMargins(dp(8), 0, 0, 0) })
        controls.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        sampleCount = tv("0 smp", 12f, MUTED)
        controls.addView(sampleCount)
        tab0.addView(controls)
        permBanner = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(12), dp(12), dp(12))
            background = android.graphics.drawable.GradientDrawable().apply {
                cornerRadius = dp(10).toFloat(); setColor(withAlpha(PINK, 0.12)); setStroke(dp(1), PINK)
            }
            addView(tv("Android needs Location / Nearby Wi-Fi permission to scan APs. Location ON bhi lagbe.", 12.5f, TEXT),
                LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            addView(tv("Allow", 14f, NEON, bold = true).apply {
                setPadding(dp(10), dp(6), dp(10), dp(6)); setOnClickListener { requestPerms() }
            })
        }
        tab0.addView(permBanner, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            setMargins(dp(12), 0, dp(12), dp(12))
        })
        content.addView(tab0)

        // Tab 1: floor plan
        val tab1 = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; tag = "tab1" }
        val presetRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(12), dp(12), dp(12), dp(4))
        }
        val presetChips = mutableListOf<TextView>()
        for (p in listOf("Bedroom", "Living", "Office")) {
            val c = chip(p, p == presetName) {
                presetName = p; room.preset(p)
                presetChips.forEachIndexed { idx, ch ->
                    refreshChip(ch, listOf("Bedroom", "Living", "Office")[idx], listOf("Bedroom", "Living", "Office")[idx] == p)
                }
                updateFloorInfo(); floor.invalidate(); scene.invalidate()
            }
            presetChips.add(c)
            presetRow.addView(c, LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { setMargins(0, 0, dp(8), 0) })
        }
        presetRow.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f))
        presetRow.addView(tv("Clear samples", 12f, PINK).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener {
                room.samples.clear(); updateFloorInfo(); floor.invalidate(); scene.invalidate()
            }
        })
        tab1.addView(presetRow)
        tab1.addView(tv("Walk-scan: jekhane dariye acho, floor plan e sei jaygay tap koro — live RSSI sample save hobe, 3D field real data diye update hobe. Router drag kore sorano jay.",
            12.5f, MUTED).apply { setPadding(dp(16), dp(4), dp(16), dp(8)) })
        tab1.addView(floor, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f).apply {
            setMargins(dp(16), 0, dp(16), dp(8))
        })
        floorInfo = tv("", 12f, MUTED).apply { setPadding(dp(16), 0, dp(16), dp(10)) }
        tab1.addView(floorInfo)
        content.addView(tab1)

        // Tab 2: AP list
        apList = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(12), dp(12), dp(12), dp(12)) }
        apScroll = ScrollView(this).apply { tag = "tab2"; addView(apList) }
        content.addView(apScroll)
        updateFloorInfo()
    }

    private fun updateFloorInfo() {
        floorInfo.text = "Room ${room.widthM}×${room.depthM} m • walls −12 dB • fridge −10 dB • wardrobe −6 dB • ${room.samples.size} walk samples"
        sampleCount.text = "${room.samples.size} smp"
    }

    private fun showTab(i: Int) {
        tab = i
        for (k in 0 until content.childCount) {
            val v = content.getChildAt(k)
            v.visibility = if (v.tag == "tab$i") View.VISIBLE else View.GONE
        }
        navLabels.forEachIndexed { idx, l ->
            l.setTextColor(if (idx == i) NEON else MUTED)
            if (idx == 2) l.text = "≋ APs (${aps.size})"
        }
        if (i == 0) scene.invalidate()
        if (i == 1) floor.invalidate()
    }

    private fun hasPerms(): Boolean {
        val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val nearby = if (Build.VERSION.SDK_INT >= 33)
            checkSelfPermission(Manifest.permission.NEARBY_WIFI_DEVICES) == PackageManager.PERMISSION_GRANTED else true
        return fine || nearby
    }
    private fun requestPerms() {
        val perms = mutableListOf(Manifest.permission.ACCESS_FINE_LOCATION)
        if (Build.VERSION.SDK_INT >= 33) perms.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        requestPermissions(perms.toTypedArray(), 42)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        perm = hasPerms(); permBanner.visibility = if (perm) View.GONE else View.VISIBLE
        refresh()
    }

    private fun refresh() {
        if (scanning) return
        scanning = true
        try {
            perm = hasPerms()
            permBanner.visibility = if (perm) View.GONE else View.VISIBLE
            try { @Suppress("DEPRECATION") wifi.startScan() } catch (e: Exception) {}
            val list = try {
                @Suppress("DEPRECATION") wifi.scanResults.map {
                    Ap(it.SSID ?: "", it.BSSID ?: "", it.level, it.frequency,
                        it.capabilities ?: "", Build.VERSION.SDK_INT >= 28 && it.is80211mcResponder)
                }.filter { it.ssid.isNotEmpty() }.sortedByDescending { it.rssi }
            } catch (e: Exception) { emptyList() }
            aps = list
            try {
                @Suppress("DEPRECATION") val info = wifi.connectionInfo
                connSsid = info.ssid?.trim('"') ?: ""; connRssi = info.rssi; connSpeed = info.linkSpeed
            } catch (e: Exception) {}
            if (selected == null) selected = list.firstOrNull()
            selected?.let { sel -> list.firstOrNull { it.bssid == sel.bssid }?.let { selected = it } }
            scene.routerLabel = selected?.ssid ?: "Router"
            subtitle.text = if (connSsid.isEmpty() || connSsid == "<unknown ssid>")
                "Not connected • ${aps.size} APs seen"
            else "$connSsid • $connRssi dBm • $connSpeed Mbps"
            renderApList()
            if (tab == 2) showTab(2)
            scene.invalidate()
            startRtt()
        } catch (e: Exception) {
        } finally { scanning = false }
    }

    private fun startRtt() {
        if (Build.VERSION.SDK_INT < 28) return
        try {
            val rtt = getSystemService(Context.WIFI_RTT_RANGING_SERVICE) as WifiRttManager
            if (!rtt.isAvailable) return
            @Suppress("DEPRECATION") val responders = wifi.scanResults.filter { it.is80211mcResponder }.take(10)
            if (responders.isEmpty()) return
            val req = RangingRequest.Builder().apply { responders.forEach { addAccessPoint(it) } }.build()
            rtt.startRanging(req, mainExecutor, object : RangingResultCallback() {
                override fun onRangingResults(results: List<RangingResult>) {
                    var changed = false
                    for (r in results) if (r.status == RangingResult.STATUS_SUCCESS) {
                        aps.firstOrNull { it.bssid.equals(r.macAddress?.toString(), true) }?.let {
                            it.rttMeters = r.distanceMm / 1000.0; changed = true
                        }
                    }
                    if (changed) renderApList()
                }
                override fun onRangingFailure(code: Int) {}
            })
        } catch (e: Exception) {}
    }

    private fun renderApList() {
        apList.removeAllViews()
        if (aps.isEmpty()) {
            apList.addView(tv(if (perm)
                "No APs yet — scanning… Android scan throttle kore (2 min e 4 bar), ektu wait koro."
                else "Permission lagbe AP scan er jonno.", 13f, MUTED).apply {
                gravity = Gravity.CENTER; setPadding(dp(24), dp(48), dp(24), dp(24))
            })
            return
        }
        for (a in aps) {
            val sel = selected?.bssid == a.bssid
            val card = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(14), dp(12), dp(14), dp(12))
                background = android.graphics.drawable.GradientDrawable().apply {
                    cornerRadius = dp(12).toFloat(); setColor(PANEL)
                    setStroke(dp(1), if (sel) NEON else LINE)
                }
                setOnClickListener { selected = a; scene.routerLabel = a.ssid; renderApList(); showTab(0) }
            }
            card.addView(tv("≋", 24f, rssiColor(a.rssi.toDouble()), bold = true).apply {
                setPadding(0, 0, dp(12), 0)
            })
            val texts = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
            texts.addView(tv(a.ssid, 15f, TEXT, bold = true))
            val rttTxt = when {
                a.rttMeters != null -> " • RTT ${"%.1f".format(a.rttMeters)} m"
                a.rtt -> " • RTT ready"
                else -> ""
            }
            texts.addView(tv("${a.band} • ch ${a.channel} • ${a.rssi} dBm • ~${"%.1f".format(a.estMeters)} m$rttTxt\n${a.bssid}", 12f, MUTED))
            card.addView(texts, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            if (sel) card.addView(tv("✓", 20f, NEON, bold = true))
            apList.addView(card, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                setMargins(0, 0, 0, dp(8))
            })
        }
    }

    private fun addSample(x: Double, y: Double) {
        val rssi = if (connRssi != 0) connRssi else selected?.rssi ?: -70
        room.samples.add(Sample(x, y, rssi))
        updateFloorInfo(); floor.invalidate(); scene.invalidate()
        Toast.makeText(this, "Sample saved: $rssi dBm — 3D field updated", Toast.LENGTH_SHORT).show()
    }

    private fun showInfo() {
        AlertDialog.Builder(this, android.R.style.Theme_Material_Dialog_Alert)
            .setTitle("How it works — honest version")
            .setMessage(
                "• Live AP scan: SSID, BSSID, RSSI, band, channel — real data from Android WifiManager.\n\n" +
                "• Distance estimate: free-space path loss formula. RTT (802.11mc) distance shown when router + phone support it.\n\n" +
                "• 3D field: log-distance propagation model + wall/furniture attenuation (ray crossing), corrected by your walk-scan samples (IDW interpolation). Red = dead zone.\n\n" +
                "• CSI limitation: phone Wi-Fi chip does not expose raw Channel State Information to apps, so true CSI imaging (seeing through walls / people) is NOT possible on a normal phone. This app builds the 3D field from RSSI + RTT + your samples — that is real, measurable data.\n\n" +
                "• Android throttles Wi-Fi scans (about 4 per 2 minutes), so AP list updates in steps; connected RSSI updates faster.")
            .setPositiveButton("OK", null)
            .show()
    }
}
