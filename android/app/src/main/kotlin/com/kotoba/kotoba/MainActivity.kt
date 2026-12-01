package com.kotoba.kotoba

import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Small bits of Android the app needs that no plugin covers, mostly
        // so the daily reminder can get through phone background limits.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kotoba/system").setMethodCallHandler { call, result ->
            when (call.method) {
                // kotoba's own page in system settings (notifications, battery).
                "openAppSettings" -> result.success(
                    tryStart(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))),
                )
                "notificationsEnabled" -> result.success(
                    (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).areNotificationsEnabled(),
                )
                // Whether Android lets kotoba run in the background unrestricted
                // (exempt from battery optimisation), which reminders need.
                "backgroundAllowed" -> result.success(
                    (getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(packageName),
                )
                // Android's own "let kotoba run in background?" dialog.
                "requestBackground" -> result.success(
                    tryStart(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))),
                )
                // Auto-start isn't an Android permission: phone makers add it in
                // their own manager apps. Open the right page where we know it.
                "openAutoStart" -> result.success(autoStartIntents().any { tryStart(it) })
                else -> result.notImplemented()
            }
        }
    }

    private fun tryStart(intent: Intent): Boolean = try {
        if (intent.resolveActivity(packageManager) == null) {
            false
        } else {
            startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        }
    } catch (e: Exception) {
        false // not exported, missing, or refused: the caller falls back
    }

    private fun autoStartIntents(): List<Intent> = listOf(
        // Transsion (itel, Tecno, Infinix): Phone Master
        Intent("com.cyin.himgr.applicationmanager.view.activities.AUTO_START_ACTIVITY"),
        component("com.transsion.phonemaster", "com.cyin.himgr.autostart.AutoStartActivity"),
        // Xiaomi, Oppo/Realme, Vivo, Huawei
        component("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
        component("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
        component("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
        component("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
    )

    private fun component(pkg: String, cls: String) = Intent().setComponent(ComponentName(pkg, cls))
}
