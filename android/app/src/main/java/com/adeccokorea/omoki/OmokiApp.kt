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
                if (d.isNotEmpty() && d != lastDirty && Store.s.account.signedIn) { lastDirty = d; delay(1200); Reminders.syncSoon(this@OmokiApp) }
                if (d.isEmpty()) lastDirty = d
            }
        }
        if (Store.s.account.signedIn) Reminders.startPeriodic(this)
    }
}
