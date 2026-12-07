package com.adeccokorea.omoki.ui

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.net.Uri
import android.provider.AlarmClock
import android.widget.Toast
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.adeccokorea.omoki.assistant.Assistant
import com.adeccokorea.omoki.assistant.Effect
import com.adeccokorea.omoki.assistant.Reply
import com.adeccokorea.omoki.data.ChatMsg
import com.adeccokorea.omoki.data.Memo
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.data.Sync
import com.adeccokorea.omoki.data.Weather
import com.adeccokorea.omoki.work.Reminders
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class AppVm(app: android.app.Application) : androidx.lifecycle.AndroidViewModel(app) {
    val ast = Assistant(app)
    var tab by mutableStateOf("today")
    var thinking by mutableStateOf(false)
    var mood by mutableStateOf("")
    var openNote by mutableStateOf<String?>(null)
    var toast by mutableStateOf<String?>(null)
    var weather by mutableStateOf(Weather.cur)

    fun refresh(full: Boolean = false) {
        viewModelScope.launch {
            weather = Weather.refresh()
            if (Store.s.account.signedIn) {
                val e = Sync.run(full)
                Reminders.mailCheck(getApplication<android.app.Application>())
                if (e != null && full) toast = e
            }
        }
    }

    /** 대화창에 보내기 → 오목이 답 (조금 생각하는 척) */
    fun send(text: String, act: Activity?) {
        val t = text.trim(); if (t.isEmpty()) return
        if (!t.startsWith("@")) Store.addChat(ChatMsg(me = true, text = t))
        viewModelScope.launch {
            thinking = true
            val started = System.currentTimeMillis()
            val r: Reply = ast.command(t) ?: ast.answer(t)
            val wait = 450L + minOf(r.text.length * 6L, 500L) - (System.currentTimeMillis() - started)
            if (wait > 0) delay(wait)
            thinking = false
            Store.addChat(ChatMsg(me = false, text = r.text, card = r.card))
            if (r.mood.isNotEmpty()) { mood = r.mood + System.currentTimeMillis() }
            r.effect?.let { runEffect(it, act) }
        }
    }

    /** 빠른 입력 (오늘 화면): 답을 대화로 넘기고 대화 탭으로 */
    fun quick(text: String, act: Activity?) { send(text, act); tab = "chat" }

    fun addEvent(title: String, start: Long, minutes: Int, allDay: Boolean, cardId: String) {
        viewModelScope.launch {
            thinking = true
            val r = Sync.addEvent(title, start, minutes, allDay)
            thinking = false
            Store.edit { st -> st.copy(chat = st.chat.map { if (it.id == cardId) it.copy(card = it.card?.put("done", r.ok)) else it }) }
            Store.addChat(ChatMsg(me = false, text = if (r.ok) "캘린더에 넣었어요! 🗓 PC 오목이에도 곧 보여요." else "못 넣었어요 · ${r.error}"))
            if (r.ok) mood = "done" + System.currentTimeMillis()
        }
    }

    fun runEffect(e: Effect, act: Activity?) {
        val ctx: Context = act ?: getApplication<android.app.Application>()
        fun start(i: Intent) = try { ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true } catch (x: ActivityNotFoundException) { false } catch (x: Exception) { false }
        when (e) {
            is Effect.OpenUrl -> {
                // 지메일은 지메일 앱으로
                val gm = if (e.url.startsWith("https://mail.google.com")) ctx.packageManager.getLaunchIntentForPackage("com.google.android.gm") else null
                if (gm != null) start(gm) else if (!start(Intent(Intent.ACTION_VIEW, Uri.parse(e.url)))) toast = "열 수 있는 앱이 없어요."
            }
            is Effect.Launch -> ctx.packageManager.getLaunchIntentForPackage(e.pkg)?.let { start(it) } ?: run { toast = "${e.name}을(를) 열 수 없어요." }
            is Effect.Settings -> if (!start(Intent(e.action))) start(Intent(android.provider.Settings.ACTION_SETTINGS))
            is Effect.Focus -> { Store.edit { it.copy(focusUntil = System.currentTimeMillis() + e.min * 60_000L, focusMin = e.min) }; tab = "today" }
            is Effect.FocusOff -> Store.edit { it.copy(focusUntil = 0) }
            is Effect.Quiet -> Store.edit { it.copy(quietUntil = System.currentTimeMillis() + e.min * 60_000L) }
            is Effect.QuietOff -> Store.edit { it.copy(quietUntil = 0) }
            is Effect.Flash -> try {
                val cm = ctx.getSystemService(CameraManager::class.java)
                val id = cm.cameraIdList.firstOrNull { cm.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true }
                if (id != null) cm.setTorchMode(id, e.on) else toast = "손전등이 없는 기기예요."
            } catch (x: Exception) { toast = "손전등을 켤 수 없어요." }
            is Effect.Alarm -> {
                val i = Intent(AlarmClock.ACTION_SET_ALARM).putExtra(AlarmClock.EXTRA_HOUR, e.hour).putExtra(AlarmClock.EXTRA_MINUTES, e.min)
                    .putExtra(AlarmClock.EXTRA_MESSAGE, e.label).putExtra(AlarmClock.EXTRA_SKIP_UI, e.days <= 1)
                if (!start(i)) toast = "알람 앱을 열 수 없어요."
                else if (e.days > 1) toast = "시계 앱에서 날짜를 한 번 확인해 주세요."
            }
            is Effect.Share -> {
                val i = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, e.text)
                if (e.pkg != null) { i.setPackage(e.pkg); if (!start(i)) start(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, e.text), "보내기")) }
                else start(Intent.createChooser(i, "보내기"))
            }
            is Effect.Copy -> copy(ctx, e.text)
            is Effect.Tab -> tab = e.tab
            is Effect.OpenNote -> { openNote = e.id }
            is Effect.Volume -> {
                val am = ctx.getSystemService(AudioManager::class.java)
                val dir = when (e.dir) { 1 -> AudioManager.ADJUST_RAISE; -1 -> AudioManager.ADJUST_LOWER; else -> AudioManager.ADJUST_MUTE }
                try { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, dir, AudioManager.FLAG_SHOW_UI) } catch (_: Exception) { }
            }
            is Effect.SendDev -> {
                val tx = if (e.fromClip) ctx.getSystemService(ClipboardManager::class.java).primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(ctx)?.toString()?.trim() else e.text
                if (tx.isNullOrEmpty()) toast = "복사한 글이 없어요." else { Store.queueClip(tx); com.adeccokorea.omoki.work.Reminders.syncSoon(ctx) }
            }
            is Effect.ClipMemo -> {
                val cb = ctx.getSystemService(ClipboardManager::class.java)
                val tx = cb.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(ctx)?.toString()?.trim()
                if (tx.isNullOrEmpty()) toast = "복사한 글이 없어요." else { Store.addMemo(Memo(text = tx)); toast = "메모에 적었어요" }
            }
        }
    }

    fun copy(ctx: Context, text: String) {
        val cb = ctx.getSystemService(ClipboardManager::class.java)
        cb.setPrimaryClip(ClipData.newPlainText("오목이", text))
        if (android.os.Build.VERSION.SDK_INT < 33) Toast.makeText(ctx, "복사했어요", Toast.LENGTH_SHORT).show()
    }
}
