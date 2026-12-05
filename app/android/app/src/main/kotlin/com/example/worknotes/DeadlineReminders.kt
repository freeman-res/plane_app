package com.example.worknotes

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

internal object DeadlineReminders {
    private const val channel = "worknotes_deadlines"
    private const val storage = "deadline_reminders"

    fun enabled(context: Context): Boolean =
        context.getSharedPreferences(storage, Context.MODE_PRIVATE).getBoolean("enabled", false)

    fun setEnabled(context: Context, enabled: Boolean) {
        context.getSharedPreferences(storage, Context.MODE_PRIVATE).edit()
            .putBoolean("enabled", enabled).apply()
    }

    fun sync(context: Context, data: String) {
        val prefs = context.getSharedPreferences(storage, Context.MODE_PRIVATE)
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val oldIds = prefs.getStringSet("ids", emptySet())?.toSet() ?: emptySet()
        for (id in oldIds) {
            val intent = Intent(context, DeadlineReceiver::class.java)
            val existing = PendingIntent.getBroadcast(context, id.toInt(), intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
            if (existing != null) {
                alarms.cancel(existing)
                existing.cancel()
            }
        }
        val nextIds = mutableSetOf<String>()
        if (enabled(context)) {
            val now = System.currentTimeMillis()
            val tasks = JSONArray(data)
            for (index in 0 until tasks.length()) {
                val task = tasks.getJSONObject(index)
                if (task.optString("status") == "done") continue
                val id = task.getInt("id")
                val due = runCatching {
                    SimpleDateFormat("yyyy-MM-dd", Locale.ROOT).apply { isLenient = false }
                        .parse(task.getString("deadline"))
                }.getOrNull()
                    ?: continue
                for (offset in 0..1) {
                    val date = Calendar.getInstance().apply {
                        time = due
                        add(Calendar.DAY_OF_MONTH, offset - 1)
                        set(Calendar.HOUR_OF_DAY, 9)
                        set(Calendar.MINUTE, 0)
                        set(Calendar.SECOND, 0)
                        set(Calendar.MILLISECOND, 0)
                    }
                    val at = date.timeInMillis
                    if (at <= now) continue
                    val alarmId = id * 2 + offset
                    val intent = Intent(context, DeadlineReceiver::class.java).apply {
                        putExtra("title", task.getString("title"))
                        putExtra("today", offset == 1)
                        putExtra("id", alarmId)
                    }
                    val pending = PendingIntent.getBroadcast(context, alarmId, intent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending)
                    nextIds.add(alarmId.toString())
                }
            }
        }
        prefs.edit().putString("tasks", data).putStringSet("ids", nextIds).apply()
    }

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(NotificationChannel(channel, "Сроки задач",
                NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    @Suppress("DEPRECATION")
    fun show(context: Context, intent: Intent) {
        ensureChannel(context)
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val open = PendingIntent.getActivity(context, 0,
            Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            Notification.Builder(context)
        }
        builder.setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(if (intent.getBooleanExtra("today", false))
                "Срок сегодня" else "Срок завтра")
            .setContentText(intent.getStringExtra("title") ?: "Задача")
            .setContentIntent(open).setAutoCancel(true)
        manager.notify(intent.getIntExtra("id", 0), builder.build())
    }

    fun restore(context: Context) {
        val prefs = context.getSharedPreferences(storage, Context.MODE_PRIVATE)
        if (enabled(context)) sync(context, prefs.getString("tasks", "[]") ?: "[]")
    }
}

class DeadlineReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DeadlineReminders.show(context, intent)
    }
}

class DeadlineBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == Intent.ACTION_BOOT_COMPLETED ||
            intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            DeadlineReminders.restore(context)
        }
    }
}
