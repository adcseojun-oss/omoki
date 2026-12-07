package com.adeccokorea.omoki

import android.app.Application
import com.adeccokorea.omoki.data.Api
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.work.Reminders
import com.adeccokorea.omoki.widget.Widgets
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class OmokiApp : Application() {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var pending: Job? = null
    @Volatile private var lastDirty: Set<String> = emptySet()

    override fun onCreate() {
        super.onCreate()
        Store.init(this)
        Api.init(this)
        Reminders.channels(this)
        Store.onChanged = {
            // 바뀌면 잠깐 모았다가 위젯·알림 갱신, 서버로 보낼 게 있으면 곧 동기화
            pending?.cancel()
            pending = scope.launch {
                delay(400)
                Widgets.updateAll(this@OmokiApp)
                Reminders.schedule(this@OmokiApp)
                val d = Store.s.dirty
                if (Store.s.account.signedIn && ((d.isNotEmpty() && d != lastDirty) || Store.clipOut().isNotEmpty())) { lastDirty = d; delay(600); Reminders.syncSoon(this@OmokiApp) }
                if (d.isEmpty()) lastDirty = d
            }
        }
        // 다른 기기(PC)에서 보낸 글: 바로 복사 + 알림 + 대화에 남김
        com.adeccokorea.omoki.data.Sync.onClip = { text ->
            try { getSystemService(android.content.ClipboardManager::class.java).setPrimaryClip(android.content.ClipData.newPlainText("오목이", text)) } catch (_: Exception) { }
            Store.addChat(com.adeccokorea.omoki.data.ChatMsg(me = false, text = "💻 PC에서 보낸 글을 복사해 뒀어요.", card = org.json.JSONObject().put("type", "copy").put("value", text)))
            Reminders.notify(this, Reminders.CH_MAIL, ("c" + text).hashCode(), "💻 PC에서 보낸 글 (복사됨)", text.take(200))
        }
        if (Store.s.account.signedIn) Reminders.startPeriodic(this)
    }
}
