package com.adeccokorea.omoki.work

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.adeccokorea.omoki.MainActivity
import com.adeccokorea.omoki.R
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.data.Sync
import com.adeccokorea.omoki.widget.Widgets
import org.json.JSONArray
import java.util.concurrent.TimeUnit

object Reminders {
    const val CH_TODO = "todo"; const val CH_EVENT = "event"; const val CH_MAIL = "mail"; const val CH_FOCUS = "focus"

    fun channels(ctx: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH_TODO, "할 일 알림", NotificationManager.IMPORTANCE_HIGH).apply { description = "알려 달라고 한 할 일" })
        nm.createNotificationChannel(NotificationChannel(CH_EVENT, "일정 알림", NotificationManager.IMPORTANCE_HIGH).apply { description = "구글 캘린더 일정 시작 전" })
        nm.createNotificationChannel(NotificationChannel(CH_MAIL, "새 메일", NotificationManager.IMPORTANCE_DEFAULT))
        nm.createNotificationChannel(NotificationChannel(CH_FOCUS, "집중 타이머", NotificationManager.IMPORTANCE_HIGH))
    }

    private fun pi(ctx: Context, code: Int, i: Intent) = PendingIntent.getBroadcast(ctx, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    /** 할 일 알림·일정 알림·집중 타이머를 다시 맞춤 */
    fun schedule(ctx: Context) {
        val am = ctx.getSystemService(AlarmManager::class.java) ?: return
        val old = Store.pref("alarms").split(",").filter { it.isNotBlank() }
        old.forEach { c -> c.toIntOrNull()?.let { am.cancel(pi(ctx, it, Intent(ctx, AlarmReceiver::class.java))) } }
        val st = Store.s; val now = System.currentTimeMillis(); val codes = ArrayList<Int>()
        val lead = Store.prefInt("leadMin", 10)
        fun set(at: Long, code: Int, type: String, id: String, title: String, body: String) {
            if (at <= now || at > now + 8 * 86_400_000L) return
            val i = Intent(ctx, AlarmReceiver::class.java).putExtra("type", type).putExtra("id", id).putExtra("title", title).putExtra("body", body)
            val p = pi(ctx, code, i)
            try {
                if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p)
                else am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, p)
                codes.add(code)
            } catch (_: Exception) { }
        }
        st.todos.filter { it.remind && it.hasTime && !it.done && !it.notified && it.due != null }.forEach { t ->
            set(t.due!!, ("t" + t.id).hashCode(), "todo", t.id, t.title, "할 일 시간이에요 · ${Kt.hm(t.due)}")
        }
        if (Store.prefBool("eventAlert", true)) st.events.filter { !it.allDay }.forEach { e ->
            if (lead > 0) set(e.start - lead * 60_000L, ("e" + e.id).hashCode(), "event", e.id, e.title, "${lead}분 뒤 시작해요 · ${Kt.hm(e.start)}" + if (e.location.isNotBlank()) " · ${e.location}" else "")
            set(e.start, ("s" + e.id).hashCode(), "event", e.id, e.title, "지금 시작해요!" + if (e.location.isNotBlank()) " · ${e.location}" else "")
        }
        if (st.focusUntil > now) set(st.focusUntil, 777001, "focus", "", "집중 끝! 🎉", "수고했어요. ${Store.prefInt("breakMin", 5)}분 쉬어 가요.")
        // 회의 중 진동으로 (시작할 때 진동, 끝나면 원래대로)
        if (Store.prefBool("meetingVibrate", true)) st.events.filter { !it.allDay && it.end - it.start <= 8 * 3600_000L }.forEach { e ->
            set(e.start, ("v" + e.id).hashCode(), "mute", e.id, e.title, "")
            set(e.end, ("w" + e.id).hashCode(), "unmute", e.id, e.title, "")
        }
        // 다음 일정이 2시간 안이면 위젯의 '몇 분 뒤'를 1분마다 새로 그림
        val nextEv = st.events.filter { !it.allDay && it.end > now }.minByOrNull { it.start }
        if (nextEv != null && nextEv.start - now < 2 * 3600_000L) set((now / 60_000 + 1) * 60_000 + 500, 777002, "tick", "", "", "")
        Store.setPref("alarms", codes.joinToString(","))
    }

    fun canNotify(ctx: Context) = Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    fun notify(ctx: Context, ch: String, id: Int, title: String, body: String, todoId: String? = null, url: String? = null) {
        if (!canNotify(ctx)) return
        val quiet = Store.s.quietUntil > System.currentTimeMillis()
        val open = Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        if (url != null) open.putExtra("openUrl", url)
        val b = NotificationCompat.Builder(ctx, ch).setSmallIcon(R.drawable.ic_stat_bird).setContentTitle(title).setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body)).setAutoCancel(true).setColor(0xFF2F5D8A.toInt())
            .setContentIntent(PendingIntent.getActivity(ctx, id, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            .setPriority(if (quiet) NotificationCompat.PRIORITY_LOW else NotificationCompat.PRIORITY_HIGH).setSilent(quiet)
        if (todoId != null) {
            b.addAction(0, "완료", pi(ctx, ("d" + todoId).hashCode(), Intent(ctx, AlarmReceiver::class.java).putExtra("type", "done").putExtra("id", todoId).putExtra("nid", id)))
            b.addAction(0, "10분 뒤", pi(ctx, ("z" + todoId).hashCode(), Intent(ctx, AlarmReceiver::class.java).putExtra("type", "snooze").putExtra("id", todoId).putExtra("nid", id)))
        }
        try { NotificationManagerCompat.from(ctx).notify(id, b.build()) } catch (_: SecurityException) { }
    }

    /** 새 메일 알림 (처음 받은 메일은 조용히 기억만) */
    fun mailCheck(ctx: Context) {
        if (!Store.prefBool("mailAlert", true)) return
        val seen = Store.pref("seenMail").split(",").filter { it.isNotBlank() }.toSet()
        val mails = Store.s.mails
        val primed = Store.prefBool("mailPrimed", false)
        val fresh = mails.filter { it.id !in seen }
        if (primed) fresh.take(3).forEach { m -> notify(ctx, CH_MAIL, ("m" + m.id).hashCode(), "✉️ ${m.sender}", m.subject, url = "https://mail.google.com/") }
        Store.setPref("seenMail", (mails.map { it.id } + seen).take(200).joinToString(","))
        Store.setPref("mailPrimed", true)
    }

    // ---------- 백그라운드 동기화 ----------
    fun startPeriodic(ctx: Context) {
        val c = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
        WorkManager.getInstance(ctx).enqueueUniquePeriodicWork("omoki-sync", ExistingPeriodicWorkPolicy.KEEP,
            PeriodicWorkRequestBuilder<SyncWorker>(15, TimeUnit.MINUTES).setConstraints(c).build())
    }
    fun syncSoon(ctx: Context) {
        val c = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
        WorkManager.getInstance(ctx).enqueueUniqueWork("omoki-sync-now", ExistingWorkPolicy.REPLACE,
            OneTimeWorkRequestBuilder<SyncWorker>().setInitialDelay(1, TimeUnit.SECONDS).setConstraints(c).build())
    }
}

class SyncWorker(ctx: Context, p: WorkerParameters) : CoroutineWorker(ctx, p) {
    override suspend fun doWork(): Result {
        Store.init(applicationContext)
        if (!Store.s.account.signedIn) return Result.success()
        Sync.run()
        Reminders.schedule(applicationContext)
        Reminders.mailCheck(applicationContext)
        Widgets.updateAll(applicationContext)
        return Result.success()
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, i: Intent) {
        Store.init(ctx)
        val id = i.getStringExtra("id") ?: ""
        val title = i.getStringExtra("title") ?: "오목이"
        val body = i.getStringExtra("body") ?: ""
        when (i.getStringExtra("type")) {
            "todo" -> {
                val t = Store.s.todos.firstOrNull { it.id == id } ?: return
                if (t.done) return
                Store.edit { st -> st.copy(todos = st.todos.map { if (it.id == id) it.copy(notified = true) else it }) }
                Reminders.notify(ctx, Reminders.CH_TODO, ("t" + id).hashCode(), "🐦 ${t.title}", body, todoId = id)
            }
            "event" -> Reminders.notify(ctx, Reminders.CH_EVENT, ("e" + id).hashCode(), "🗓 $title", body)
            "focus" -> {
                Store.edit { it.copy(focusUntil = 0) }
                Reminders.notify(ctx, Reminders.CH_FOCUS, 777001, title, body)
            }
            "mute" -> try {
                // 소리 → 진동, 진동 → 무음 (무음은 방해 금지 권한이 있을 때), 무음이면 그대로
                val am = ctx.getSystemService(android.media.AudioManager::class.java)
                val nm = ctx.getSystemService(android.app.NotificationManager::class.java)
                val mode = am.ringerMode
                val to = when {
                    mode == android.media.AudioManager.RINGER_MODE_NORMAL -> android.media.AudioManager.RINGER_MODE_VIBRATE
                    mode == android.media.AudioManager.RINGER_MODE_VIBRATE && nm.isNotificationPolicyAccessGranted -> android.media.AudioManager.RINGER_MODE_SILENT
                    else -> -1
                }
                if (to >= 0 && Store.pref("mutedBy").isEmpty()) {
                    am.ringerMode = to
                    Store.setPref("mutedBy", id); Store.setPref("mutedPrev", mode); Store.setPref("mutedTo", to)
                    val what = if (to == android.media.AudioManager.RINGER_MODE_VIBRATE) "진동으로" else "무음으로"
                    Reminders.notify(ctx, Reminders.CH_EVENT, ("v" + id).hashCode(), "🤫 회의 중이라 $what 바꿨어요", "$title · 끝나면 원래대로 되돌릴게요")
                }
            } catch (_: Exception) { }
            "unmute" -> try {
                val am = ctx.getSystemService(android.media.AudioManager::class.java)
                val now = System.currentTimeMillis()
                val by = Store.pref("mutedBy")
                val other = Store.s.events.firstOrNull { !it.allDay && it.id != id && it.start <= now && it.end > now }
                if (by.isNotEmpty() && other == null) {
                    if (am.ringerMode == Store.prefInt("mutedTo", -9)) am.ringerMode = Store.prefInt("mutedPrev", android.media.AudioManager.RINGER_MODE_NORMAL)
                    NotificationManagerCompat.from(ctx).cancel(("v" + by).hashCode())
                    Store.setPref("mutedBy", "")
                } else if (other != null && by.isNotEmpty()) Store.setPref("mutedBy", other.id)
            } catch (_: Exception) { }
            "tick" -> { }
            "done" -> {
                Store.toggleTodo(id)
                NotificationManagerCompat.from(ctx).cancel(i.getIntExtra("nid", 0))
                Reminders.syncSoon(ctx)
            }
            "snooze" -> {
                Store.updateTodo(id) { it.copy(due = System.currentTimeMillis() + 10 * 60_000L, hasTime = true, remind = true, notified = false) }
                NotificationManagerCompat.from(ctx).cancel(i.getIntExtra("nid", 0))
                Reminders.syncSoon(ctx)
            }
        }
        Reminders.schedule(ctx)
        Widgets.updateAllAsync(ctx)
    }
}

class BootReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, i: Intent) {
        Store.init(ctx)
        Reminders.schedule(ctx)
        Reminders.startPeriodic(ctx)
    }
}

internal fun JSONArray.strings(): List<String> = (0 until length()).map { optString(it) }
