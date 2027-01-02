package com.shujian.shujian

import android.content.ContentValues
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Environment
import android.provider.MediaStore
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import android.graphics.Bitmap
import android.graphics.Canvas
import android.view.ActionMode
import android.view.KeyEvent
import android.view.ViewGroup
import android.webkit.WebView
import android.view.Menu
import android.view.MenuInflater
import android.view.View
import android.widget.PopupMenu
import androidx.core.content.FileProvider
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.documentscanner.GmsDocumentScanner
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

class MainActivity : FlutterActivity() {
    // ── 外部导入（作者 12-14）：别的 App「用其他应用打开 / 分享」给书笺的文件 ──
    // 先把 content:// 里的内容复制进缓存目录 intake/，再把本地路径交给 Dart 的导入器。
    // Dart 还没准备好时先攒着（pending），Dart 端开始监听后调 takePending 取走。
    private var intakeChannel: MethodChannel? = null

    // ── 音量键翻页（作者 12-14）：只在阅读页打开开关时拦截，其余时候音量键照常调音量 ──
    private var volumeChannel: MethodChannel? = null
    private var volumeKeysEnabled = false
    private var selectionChannel: MethodChannel? = null

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (volumeKeysEnabled && (code == KeyEvent.KEYCODE_VOLUME_DOWN || code == KeyEvent.KEYCODE_VOLUME_UP)) {
            // 按下那一下翻页；长按连发和抬起都吞掉，不让系统弹音量条
            if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                volumeChannel?.invokeMethod("turn", if (code == KeyEvent.KEYCODE_VOLUME_DOWN) 1 else -1)
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }
    private val pending = mutableListOf<String>()
    private var dartListening = false
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    /** 当前网络：none 没联网 / metered 计流量 / unmetered 不计流量。开着 VPN 时看它底下的真实网络：
     *  很多代理软件没声明自己不计流量，系统会把 VPN 一律当成计流量，连着 Wi-Fi 也会误判。 */
    private fun networkKind(): String {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as ConnectivityManager
        val active = cm.getNetworkCapabilities(cm.activeNetwork) ?: return "none"
        @Suppress("DEPRECATION")
        val unmetered = if (!active.hasTransport(NetworkCapabilities.TRANSPORT_VPN))
            active.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        else cm.allNetworks.mapNotNull { cm.getNetworkCapabilities(it) }.any {
            !it.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        }
        return if (unmetered) "unmetered" else "metered"
    }

    private fun urisOf(intent: Intent?): List<Uri> {
        if (intent == null) return emptyList()
        return when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND -> listOfNotNull(
                @Suppress("DEPRECATION") intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            )
            Intent.ACTION_SEND_MULTIPLE ->
                @Suppress("DEPRECATION") (intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: arrayListOf())
            else -> emptyList()
        }
    }

    private fun displayName(uri: Uri): String {
        if (uri.scheme == "content") {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0)?.let { if (it.isNotBlank()) return it }
            }
        }
        return uri.lastPathSegment?.substringAfterLast('/')?.takeIf { it.isNotBlank() } ?: getString(R.string.unnamed_file)
    }

    private fun receive(intent: Intent?) {
        val uris = urisOf(intent)
        if (uris.isEmpty()) return
        Thread {
            val paths = mutableListOf<String>()
            val errors = mutableListOf<String>()
            val dir = File(cacheDir, "intake/${System.currentTimeMillis()}").apply { mkdirs() }
            for (uri in uris) {
                try {
                    // 文件名里的路径分隔符换掉，防止写出目录
                    val name = displayName(uri).replace('/', '_').replace('\\', '_')
                    val out = File(dir, name)
                    val input = contentResolver.openInputStream(uri) ?: throw IllegalStateException("打不开 $uri")
                    input.use { i -> out.outputStream().use { o -> i.copyTo(o) } }
                    paths.add(out.absolutePath)
                } catch (e: Exception) {
                    errors.add("${e.javaClass.simpleName}: ${e.message}")
                }
            }
            main.post { deliver(paths, errors) }
        }.start()
    }

    private fun deliver(paths: List<String>, errors: List<String>) {
        val ch = intakeChannel
        if (dartListening && ch != null) {
            if (paths.isNotEmpty()) ch.invokeMethod("incoming", paths)
            for (e in errors) ch.invokeMethod("failed", e)
        } else {
            pending.addAll(paths)
            pendingErrors.addAll(errors)
        }
    }
    private val pendingErrors = mutableListOf<String>()

    /**
     * 阅读页选字时，WebView 会起系统浮动工具条（复制/分享/全选/网页搜索），它是独立窗口，
     * 会盖住我们自己的「高亮标记 | 添加笔记 | 拷贝 | 搜索」菜单（照 Apple Books）。
     * 这里把浮动 ActionMode 换成一个不显示任何东西的空壳：
     * 不能返回 null —— Chromium 拿到 null 会当作失败并清掉选区；返回空壳后选区保留，
     * 选字菜单完全由 Flutter 画。Flutter 自己的输入框不用 ActionMode，不受影响。
     */
    override fun onWindowStartingActionMode(callback: ActionMode.Callback, type: Int): ActionMode? {
        if (type != ActionMode.TYPE_FLOATING) return super.onWindowStartingActionMode(callback, type)
        // Chromium 新建浮动工具条 = 选区稳定（长按松手、拖把手结束）。拖把手时 Flutter 和网页都收不到触点，
        // 只有这里知道拖完了；通知 Dart 让引擎此刻再把越出当前页的选区夹回（拖动途中改选区会让把手消失）
        selectionChannel?.invokeMethod("settled", null)
        return SilentActionMode(this, callback) { selectionChannel?.invokeMethod("dragging", null) }
    }

    private class SilentActionMode(
        activity: FlutterActivity,
        private val callback: ActionMode.Callback,
        private val onDragStart: () -> Unit,
    ) : ActionMode() {
        private val anchor = View(activity)
        private val menu: Menu = PopupMenu(activity, anchor).menu
        private var finished = false
        override fun setTitle(title: CharSequence?) {}
        override fun setTitle(resId: Int) {}
        override fun setSubtitle(subtitle: CharSequence?) {}
        override fun setSubtitle(resId: Int) {}
        override fun setCustomView(view: View?) {}
        override fun invalidate() {}
        // Chromium 开始拖把手时调 hide(正数) 把工具条藏起来（拖得久会再调）；拖完新建一个工具条（见上面 settled）
        override fun hide(duration: Long) { if (duration > 0) onDragStart() }
        override fun finish() {
            if (finished) return
            finished = true
            // 让 WebView 知道工具条已收起，它才会复位自己的状态
            callback.onDestroyActionMode(this)
        }
        // 必须报自己是浮动类型：否则 Chromium 当它是普通工具条，拖把手开始 / 结束时不走 hide / 重建流程
        override fun getType(): Int = ActionMode.TYPE_FLOATING
        override fun getMenu(): Menu = menu
        override fun getTitle(): CharSequence? = null
        override fun getSubtitle(): CharSequence? = null
        override fun getCustomView(): View? = null
        override fun getMenuInflater(): MenuInflater = MenuInflater(anchor.context)
    }

    /** 找到正在显示的阅读页 WebView（平台视图挂在 Flutter 的视图树里）。 */
    private fun findWebView(v: View): WebView? {
        if (v is WebView && v.isShown) return v
        if (v is ViewGroup) for (i in 0 until v.childCount) findWebView(v.getChildAt(i))?.let { return it }
        return null
    }

    private companion object {
        const val REQ_SCAN = 4711
        const val REQ_SAVE_IMAGES = 4712
    }

    /** 正在等系统扫描界面返回的那次调用（同一时间只允许一次）。 */
    private var pendingScan: MethodChannel.Result? = null
    private var pendingSave: ((Boolean) -> Unit)? = null

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_SAVE_IMAGES) return
        val cb = pendingSave
        pendingSave = null
        cb?.invoke(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
    }

    // 便签长图存相册：安卓 10+ 走 MediaStore（不用权限，存到 Pictures/<相册>）；9 及以下写公共图片目录再让媒体库收录。
    // 在后台线程写，写完回主线程报结果；任何一步失败都把原话报回去。
    private fun saveImages(files: List<File>, album: String, result: MethodChannel.Result) {
        Thread {
            try {
                val where = "${Environment.DIRECTORY_PICTURES}/$album"
                for (f in files) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        val values = ContentValues().apply {
                            put(MediaStore.Images.Media.DISPLAY_NAME, f.name)
                            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                            put(MediaStore.Images.Media.RELATIVE_PATH, where)
                            put(MediaStore.Images.Media.IS_PENDING, 1)
                        }
                        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                            ?: throw IllegalStateException("相册拒绝新建图片：${f.name}")
                        try {
                            val out = contentResolver.openOutputStream(uri)
                                ?: throw IllegalStateException("打不开相册里的新图片：$uri")
                            out.use { o -> f.inputStream().use { it.copyTo(o) } }
                            values.clear()
                            values.put(MediaStore.Images.Media.IS_PENDING, 0)
                            contentResolver.update(uri, values, null, null)
                        } catch (e: Exception) {
                            contentResolver.delete(uri, null, null)
                            throw e
                        }
                    } else {
                        @Suppress("DEPRECATION")
                        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), album)
                        if (!dir.exists() && !dir.mkdirs()) throw IllegalStateException("建不了相册文件夹：${dir.path}")
                        var target = File(dir, f.name)
                        var n = 2
                        while (target.exists()) target = File(dir, "${f.nameWithoutExtension} ($n).${f.extension}").also { n++ }
                        f.copyTo(target)
                        MediaScannerConnection.scanFile(this, arrayOf(target.path), arrayOf("image/png"), null)
                    }
                }
                runOnUiThread { result.success(where) }
            } catch (e: Exception) {
                runOnUiThread { result.error("save_failed", "${e.javaClass.simpleName}: ${e.message}", null) }
            }
        }.start()
    }

    @Deprecated("FlutterActivity 不是 ComponentActivity，只能用旧的 onActivityResult 接扫描结果")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQ_SCAN) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val r = pendingScan ?: return
        pendingScan = null
        if (resultCode != RESULT_OK) {
            r.success(emptyList<String>()) // 用户取消
            return
        }
        try {
            val pages = GmsDocumentScanningResult.fromActivityResultIntent(data)?.pages ?: emptyList()
            // 扫描器把图放在它自己的位置，复制到书笺缓存里再交给 Dart，由附件仓库正式收进来
            val dir = File(cacheDir, "scans").apply { deleteRecursively(); mkdirs() }
            val out = pages.mapIndexed { i, page ->
                val f = File(dir, "scan-${System.currentTimeMillis()}-${i + 1}.jpg")
                val input = contentResolver.openInputStream(page.imageUri)
                    ?: throw IllegalStateException("打不开扫描结果：${page.imageUri}")
                input.use { inp -> f.outputStream().use { inp.copyTo(it) } }
                f.path
            }
            r.success(out)
        } catch (e: Exception) {
            r.error("scan_failed", "${e.javaClass.simpleName}: ${e.message}", null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        volumeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/volume_keys").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "setEnabled") return@setMethodCallHandler result.notImplemented()
                volumeKeysEnabled = call.arguments as? Boolean ?: false
                result.success(null)
            }
        }
        // 全屏阅读页脚电量：读系统粘性广播，不加第三方包、不造假数据
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/device").setMethodCallHandler { call, result ->
            if (call.method != "battery") return@setMethodCallHandler result.notImplemented()
            val intent = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
            val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
            val status = intent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
            val pct = if (level >= 0 && scale > 0) ((level * 100) / scale).coerceIn(0, 100) else null
            val charging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL
            result.success(mapOf("level" to pct, "charging" to charging))
        }
        selectionChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/selection")
        intakeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/intake").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "takePending") return@setMethodCallHandler result.notImplemented()
                dartListening = true
                result.success(mapOf("paths" to pending.toList(), "errors" to pendingErrors.toList()))
                pending.clear()
                pendingErrors.clear()
            }
        }
        // 仿真翻页：把当前书页拍成快照交给 Flutter 去卷。只拍 WebView 本身，不含 Flutter 叠在上面的东西，
        // 所以翻页动画盖住页面时也能拍到底下换好的新页。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/snapshot").setMethodCallHandler { call, result ->
            if (call.method != "capture") return@setMethodCallHandler result.notImplemented()
            val scale = (call.argument<Double>("scale") ?: 0.6).toFloat()
            val web = findWebView(window.decorView)
            if (web == null || web.width == 0 || web.height == 0) {
                result.error("no_webview", "没有找到正在显示的阅读页 WebView", null)
                return@setMethodCallHandler
            }
            try {
                val w = (web.width * scale).toInt().coerceAtLeast(1)
                val h = (web.height * scale).toInt().coerceAtLeast(1)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                canvas.scale(scale, scale)
                web.draw(canvas)
                val buf = ByteBuffer.allocate(bmp.byteCount)
                bmp.copyPixelsToBuffer(buf) // ARGB_8888 在内存里按 RGBA 字节排列
                bmp.recycle()
                result.success(mapOf("width" to w, "height" to h, "pixels" to buf.array()))
            } catch (e: Exception) {
                result.error("capture_failed", "${e.javaClass.simpleName}: ${e.message}", null)
            }
        }
        // 软件内更新：读当前版本号；把下载好的安装包交给系统安装器（用户在系统界面确认）
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "version" -> try {
                    result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                } catch (e: Exception) {
                    result.error("version_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                }
                "abis" -> result.success(Build.SUPPORTED_ABIS.toList())
                "network" -> try {
                    result.success(networkKind())
                } catch (e: Exception) {
                    result.error("network_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                }
                "install" -> {
                    val path = call.argument<String>("path")
                    val file = path?.let { File(it) }
                    if (file == null || !file.exists()) {
                        result.error("no_file", "安装包不存在：$path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        // 安卓 8.0 起，每个 App 要单独被允许「安装未知应用」：没允许就带用户去那个设置页
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                            startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                            result.success("needs_permission")
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success("started")
                    } catch (e: Exception) {
                        result.error("install_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // 错误报告：设备信息写进报告头；打开邮件 App，收件人/标题/正文/附件都填好，由用户最后确认发送
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/report").setMethodCallHandler { call, result ->
            when (call.method) {
                "deviceInfo" -> try {
                    val pi = packageManager.getPackageInfo(packageName, 0)
                    @Suppress("DEPRECATION")
                    val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) pi.longVersionCode else pi.versionCode.toLong()
                    result.success(mapOf(
                        "版本" to "${pi.versionName} ($code)",
                        "安卓" to "${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
                        "机型" to "${Build.MANUFACTURER} ${Build.MODEL}",
                    ))
                } catch (e: Exception) {
                    result.error("info_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                }
                "email" -> {
                    val path = call.argument<String>("path")
                    val file = path?.let { File(it) }
                    if (file == null || !file.exists()) {
                        result.error("no_file", "报告文件不存在：$path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_EMAIL, arrayOf(call.argument<String>("to")))
                            putExtra(Intent.EXTRA_SUBJECT, call.argument<String>("subject"))
                            putExtra(Intent.EXTRA_TEXT, call.argument<String>("body"))
                            putExtra(Intent.EXTRA_STREAM, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(send, call.argument<String>("chooser")).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        })
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("email_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // 便签分享：交给系统分享面板，发给谁由用户选；文件只能是缓存目录 shares/ 下的（FileProvider 只开放这里）
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/share").setMethodCallHandler { call, result ->
            try {
                val chooser = call.argument<String>("chooser")
                val subject = call.argument<String>("subject")
                when (call.method) {
                    "text" -> {
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                            if (subject != null) putExtra(Intent.EXTRA_SUBJECT, subject)
                        }
                        startActivity(Intent.createChooser(send, chooser))
                        result.success(null)
                    }
                    "files" -> {
                        val paths = call.argument<List<String>>("paths") ?: emptyList()
                        val files = paths.map { File(it) }
                        val missing = files.firstOrNull { !it.exists() }
                        if (files.isEmpty() || missing != null) {
                            result.error("no_file", "要分享的文件不存在：${missing?.path ?: "（空）"}", null)
                            return@setMethodCallHandler
                        }
                        val uris = ArrayList(files.map { FileProvider.getUriForFile(this, "$packageName.files", it) })
                        val send = if (uris.size == 1) {
                            Intent(Intent.ACTION_SEND).apply { putExtra(Intent.EXTRA_STREAM, uris[0]) }
                        } else {
                            Intent(Intent.ACTION_SEND_MULTIPLE).apply { putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris) }
                        }.apply {
                            type = call.argument<String>("mime") ?: "*/*"
                            if (subject != null) putExtra(Intent.EXTRA_SUBJECT, subject)
                            // 系统分享面板顶部的预览图也要读权限
                            clipData = android.content.ClipData.newRawUri(null, uris[0]).also { c ->
                                uris.drop(1).forEach { c.addItem(android.content.ClipData.Item(it)) }
                            }
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(send, chooser).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        })
                        result.success(null)
                    }
                    "saveImages" -> {
                        val files = (call.argument<List<String>>("paths") ?: emptyList()).map { File(it) }
                        val missing = files.firstOrNull { !it.exists() }
                        if (files.isEmpty() || missing != null) {
                            result.error("no_file", "要存的图片不存在：${missing?.path ?: "（空）"}", null)
                            return@setMethodCallHandler
                        }
                        val album = call.argument<String>("album") ?: "Shujian"
                        val perm = android.Manifest.permission.WRITE_EXTERNAL_STORAGE
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                            checkSelfPermission(perm) != PackageManager.PERMISSION_GRANTED) {
                            if (pendingSave != null) {
                                result.error("busy", "上一次存相册还在等权限", null)
                                return@setMethodCallHandler
                            }
                            pendingSave = { granted ->
                                if (granted) saveImages(files, album, result)
                                else result.error("permission_denied", "没有得到存储权限，图片没有存进相册", null)
                            }
                            requestPermissions(arrayOf(perm), REQ_SAVE_IMAGES)
                            return@setMethodCallHandler
                        }
                        saveImages(files, album, result)
                    }
                    "view" -> {
                        val file = File(call.argument<String>("path") ?: "")
                        if (!file.exists()) {
                            result.error("no_file", "附件文件不存在：${file.path}", null)
                            return@setMethodCallHandler
                        }
                        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
                        val view = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, call.argument<String>("mime")?.takeIf { it.isNotBlank() } ?: "*/*")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(view, chooser).apply {
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        })
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("share_failed", "${e.javaClass.simpleName}: ${e.message}", null)
            }
        }
        // 便签「扫描文档」「提取文字」
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/vision").setMethodCallHandler { call, result ->
            when (call.method) {
                "scan" -> {
                    if (pendingScan != null) {
                        result.error("busy", "上一次扫描还没结束", null)
                        return@setMethodCallHandler
                    }
                    val options = GmsDocumentScannerOptions.Builder()
                        .setGalleryImportAllowed(true)
                        .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG)
                        .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
                        .build()
                    val scanner: GmsDocumentScanner = GmsDocumentScanning.getClient(options)
                    scanner.getStartScanIntent(this)
                        .addOnSuccessListener { sender ->
                            pendingScan = result
                            try {
                                @Suppress("DEPRECATION")
                                startIntentSenderForResult(sender, REQ_SCAN, null, 0, 0, 0)
                            } catch (e: Exception) {
                                pendingScan = null
                                result.error("scan_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                            }
                        }
                        .addOnFailureListener { e ->
                            result.error("scan_unavailable", "${e.javaClass.simpleName}: ${e.message}", null)
                        }
                }
                "ocr" -> {
                    val path = call.argument<String>("path") ?: ""
                    val file = File(path)
                    if (!file.exists()) {
                        result.error("no_file", "要识别的图片不存在：$path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val image = InputImage.fromFilePath(this, Uri.fromFile(file))
                        val recognizer = TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
                        recognizer.process(image)
                            .addOnSuccessListener { text -> result.success(text.text) }
                            .addOnFailureListener { e -> result.error("ocr_failed", "${e.javaClass.simpleName}: ${e.message}", null) }
                            .addOnCompleteListener { recognizer.close() }
                    } catch (e: Exception) {
                        result.error("ocr_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        // TXT 导入：GB18030 等编码交给 java.nio.charset 解码（Dart 只有 UTF-8 / Latin-1）
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shujian/charset").setMethodCallHandler { call, result ->
            when (call.method) {
                "decode" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val name = call.argument<String>("charset")
                    if (bytes == null || name == null) {
                        result.error("bad_args", "缺少 bytes 或 charset", null)
                        return@setMethodCallHandler
                    }
                    try {
                        // 遇到非法字节直接报错，不静默替换成问号（报真话）
                        val decoder = Charset.forName(name).newDecoder()
                            .onMalformedInput(CodingErrorAction.REPORT)
                            .onUnmappableCharacter(CodingErrorAction.REPORT)
                        result.success(decoder.decode(ByteBuffer.wrap(bytes)).toString())
                    } catch (e: Exception) {
                        result.error("decode_failed", "${e.javaClass.simpleName}: ${e.message}", null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
