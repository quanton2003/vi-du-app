package com.example.vi_du

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.net.Uri
import android.Manifest
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val backups by lazy { LocalBackup(this) }
    private var pending: MethodChannel.Result? = null
    private var data: String? = null
    private var alerts: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(DebtAlarm.TARGET)?.let { alerts?.invokeMethod("open", it) }
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        backups.attach(MethodChannel(engine.dartExecutor.binaryMessenger, "vidu/backup"))
        alerts = MethodChannel(engine.dartExecutor.binaryMessenger, "vidu/reminders")
        alerts?.setMethodCallHandler { call, result ->
            when (call.method) {
                "target" -> {
                    result.success(intent.getStringExtra(DebtAlarm.TARGET))
                    intent.removeExtra(DebtAlarm.TARGET)
                }
                "settings" -> {
                    val settings = if (Build.VERSION.SDK_INT >= 26)
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    startActivity(settings)
                    result.success(null)
                }
                "sync" -> {
                    val dates = call.arguments as Map<*, *>
                    val prefs = getSharedPreferences("debt_alerts", MODE_PRIVATE)
                    if (dates.isNotEmpty() && Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
                        !prefs.getBoolean("asked", false)) {
                        prefs.edit().putBoolean("asked", true).apply()
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 8733)
                    }
                    result.success(DebtAlarm.refresh(this, dates))
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "vidu/files").setMethodCallHandler { call, result ->
            if (pending != null) {
                result.error("busy", null, null)
            } else {
                pending = result
                data = call.arguments as? String
                val save = call.method == "save"
                val intent = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                intent.type = if (save) "application/json" else "*/*"
                if (save) intent.putExtra(Intent.EXTRA_TITLE, "ViDu.json")
                try {
                    startActivityForResult(intent, 8732)
                } catch (e: Exception) {
                    pending = null
                    data = null
                    result.error("file", null, null)
                }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, intent: Intent?) {
        if (requestCode == LocalBackup.PICK) return backups.picked(resultCode, intent)
        if (requestCode != 8732) return super.onActivityResult(requestCode, resultCode, intent)
        val reply = pending ?: return
        val content = data
        pending = null
        data = null
        val uri = intent?.data
        if (resultCode != Activity.RESULT_OK || uri == null) return reply.success(null)
        Thread {
            try {
                require(uri.scheme == "content")
                val value = if (content != null) {
                    requireNotNull(contentResolver.openOutputStream(uri, "wt")).bufferedWriter().use { it.write(content) }
                    "ok"
                } else {
                    requireNotNull(contentResolver.openInputStream(uri)).bufferedReader().use { it.readText() }
                }
                runOnUiThread { reply.success(value) }
            } catch (e: Exception) {
                runOnUiThread { reply.error("file", null, null) }
            }
        }.start()
    }
}

