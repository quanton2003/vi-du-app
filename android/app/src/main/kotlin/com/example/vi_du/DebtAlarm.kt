package com.example.vi_du

import android.app.*
import android.content.*
import android.os.Build
import org.json.JSONObject
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.*

class DebtAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        refresh(context)
    }

    companion object {
        private const val CHANNEL = "debt_due"
        private const val ID = 712
        const val TARGET = "debt_day"

        fun refresh(context: Context, dates: Map<*, *>? = null): Boolean {
            val prefs = context.getSharedPreferences("debt_alerts", Context.MODE_PRIVATE)
            val data = if (dates == null) JSONObject(prefs.getString("days", "{}") ?: "{}")
                else JSONObject(dates).also { prefs.edit().putString("days", it.toString()).apply() }
            val notifications = requireNotNull(context.getSystemService(NotificationManager::class.java))
            if (Build.VERSION.SDK_INT >= 26) {
                notifications.createNotificationChannel(NotificationChannel(
                    CHANNEL, "Nhắc trả nợ trước một ngày", NotificationManager.IMPORTANCE_DEFAULT))
            }
            val enabled = (Build.VERSION.SDK_INT < 24 || notifications.areNotificationsEnabled()) &&
                (Build.VERSION.SDK_INT < 26 || notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE)
            val alarms = requireNotNull(context.getSystemService(AlarmManager::class.java))
            val alarm = PendingIntent.getBroadcast(context, ID, Intent(context, DebtAlarm::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            alarms.cancel(alarm)
            val now = Calendar.getInstance()
            val iso = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            val today = iso.format(now.time)
            val amount = data.optLong(today, 0)
            val sent = prefs.getString("sent", "")
            val signature = "$today:$amount"
            if (sent != signature) {
                notifications.cancel(ID)
                prefs.edit().remove("sent").apply()
            }
            if (!enabled) return false

            // Keep just the next alarm, even for loans with hundreds of periods.
            val keys = data.keys().asSequence().filter { it >= today }.sorted()
            for (key in keys) {
                val parsed = iso.parse(key) ?: continue
                val at = Calendar.getInstance().apply {
                    time = parsed
                    set(Calendar.HOUR_OF_DAY, 8)
                }
                if (at.after(now)) {
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.timeInMillis, alarm)
                    break
                }
                if (sent == signature) continue
                at.add(Calendar.DAY_OF_MONTH, 1)
                val launch = Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra(TARGET, iso.format(at.time))
                val open = PendingIntent.getActivity(context, ID, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                val due = SimpleDateFormat("dd/MM", Locale.US).format(at.time)
                val total = NumberFormat.getIntegerInstance(Locale("vi", "VN")).format(amount)
                @Suppress("DEPRECATION")
                val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
                    else Notification.Builder(context)
                if (Build.VERSION.SDK_INT >= 26) {
                    at.set(Calendar.HOUR_OF_DAY, 0)
                    builder.setTimeoutAfter(at.timeInMillis - now.timeInMillis)
                }
                val notice = builder.setSmallIcon(R.drawable.ic_debt)
                    .setContentTitle("Ngày mai ($due) đến hạn trả nợ")
                    .setContentText("Cần trả $total ₫. Chạm để xem lịch.")
                    .setContentIntent(open).setAutoCancel(true)
                    .setVisibility(Notification.VISIBILITY_PRIVATE)
                    .setOnlyAlertOnce(true)
                    .build()
                try {
                    notifications.notify(ID, notice)
                    prefs.edit().putString("sent", signature).apply()
                } catch (_: SecurityException) {
                    return false
                }
            }
            return true
        }
    }
}

