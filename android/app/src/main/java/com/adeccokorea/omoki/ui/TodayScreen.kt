package com.adeccokorea.omoki.ui

import android.app.Activity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adeccokorea.omoki.data.AppState
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Note
import com.adeccokorea.omoki.data.Store
import kotlinx.coroutines.delay

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TodayScreen(st: AppState, vm: AppVm) {
    val act = LocalContext.current as? Activity
    var input by remember { mutableStateOf("") }
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) { while (true) { delay(15_000); now = System.currentTimeMillis() } }
    val today = Kt.today()
    val w = vm.weather
    val evs = st.events.filter { it.start < Kt.ms(today.plusDays(1)) && it.end > now }.sortedBy { it.start }
    val todos = st.todos.filter { !it.done && (Kt.group(it) == "오늘" || Kt.group(it) == "밀린 일") || (it.done && it.doneAt != null && Kt.ld(it.doneAt) == today && it.due != null && !Kt.ld(it.due).isAfter(today)) }
        .sortedWith(compareBy({ it.done }, { !it.pri }, { it.due ?: Long.MAX_VALUE }))
    val left = todos.count { !it.done }
    val next = evs.firstOrNull { !it.allDay && it.start > now }
    val name = st.account.name.ifBlank { "" }

    Column(Modifier.fillMaxSize()) {
        PullToRefreshBox(isRefreshing = st.syncing, onRefresh = { vm.refresh(full = false) }, modifier = Modifier.weight(1f)) {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = androidx.compose.foundation.layout.PaddingValues(start = 20.dp, end = 20.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                item {
                    Column(Modifier.statusBarsPadding().padding(top = 18.dp, bottom = 2.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(Kt.mdw(now) + (w?.let { " · ${it.emoji} ${it.text} ${it.temp}°" } ?: ""), style = T.Small, modifier = Modifier.weight(1f))
                            SyncChip(st) { vm.refresh(full = false) }
                        }
                        Text("오늘", style = T.H1)
                    }
                }
                item {
                    // 오목이 말풍선 → 대화로
                    Row(Modifier.fillMaxWidth().press { vm.tab = "chat" }, verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Bird(48.dp, vm.mood)
                        val msg = greeting(now, name, left, next?.let { (it.start - now) / 60000 to it.title }, st.focusUntil > now)
                        Box(Modifier.weight(1f).clip(RoundedCornerShape(6.dp, 20.dp, 20.dp, 20.dp)).background(C.Card).border(1.dp, C.Line, RoundedCornerShape(6.dp, 20.dp, 20.dp, 20.dp)).padding(horizontal = 14.dp, vertical = 10.dp)) {
                            Column {
                                Text(msg, style = T.Body.copy(lineHeight = T.Body.lineHeight))
                                Text("대화로 이어가기 ›", style = T.Tiny.copy(color = C.Accent), modifier = Modifier.padding(top = 4.dp))
                            }
                        }
                    }
                }
                if (st.focusUntil > now) item { FocusCard(st.focusUntil, st.focusMin, now) { Store.edit { it.copy(focusUntil = 0) } } }
                if (st.quietUntil > now) item {
                    CardBox(color = C.AccentSoft, pad = androidx.compose.foundation.layout.PaddingValues(horizontal = 16.dp, vertical = 12.dp), onClick = { Store.edit { it.copy(quietUntil = 0) } }) {
                        Text("🤫 ${Kt.hm(st.quietUntil)}까지 조용히 하는 중 · 눌러서 끄기", style = T.Small.copy(color = C.Accent))
                    }
                }
                item {
                    CardBox {
                        Column(Modifier.animateContentSize()) {
                            SectionHead("일정", if (st.account.signedIn) "구글 캘린더" else "로그인하면 보여요", onRight = if (!st.account.signedIn) ({ vm.tab = "settings" }) else null)
                            Spacer(Modifier.height(6.dp))
                            if (!st.account.signedIn) Text("설정에서 로그인하면 회사 캘린더 일정이 여기 보여요.", style = T.Small)
                            else if (evs.isEmpty()) Text("오늘은 남은 일정이 없어요. 여유로운 하루!", style = T.Small)
                            else evs.take(4).forEach { e -> EventRow(e, highlight = e == next) }
                            if (evs.size > 4) Text("외 ${evs.size - 4}개", style = T.Tiny, modifier = Modifier.padding(top = 4.dp))
                        }
                    }
                }
                item {
                    CardBox(pad = androidx.compose.foundation.layout.PaddingValues(start = 16.dp, end = 12.dp, top = 14.dp, bottom = 8.dp)) {
                        Column(Modifier.animateContentSize()) {
                            SectionHead("할 일", if (todos.isEmpty()) "" else "${left}개 남음", onRight = { vm.tab = "tasks" })
                            if (todos.isEmpty()) Text("오늘 할 일이 없어요. 아래 칸에 '내일 3시 회의'처럼 적어 보세요.", style = T.Small, modifier = Modifier.padding(vertical = 8.dp))
                            todos.take(7).forEach { t ->
                                androidx.compose.runtime.key(t.id) { TodoRow(t, onToggle = { Store.toggleTodo(t.id) }, compact = true) }
                            }
                            if (todos.size > 7) Text("외 ${todos.size - 7}개 · 할 일 탭에서 보기", style = T.Tiny.copy(color = C.Accent), modifier = Modifier.padding(start = 12.dp, top = 2.dp, bottom = 6.dp).press { vm.tab = "tasks" })
                        }
                    }
                }
                item {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        val pad = st.notes.firstOrNull { it.id == Note.PAD_ID } ?: st.notes.maxByOrNull { it.updated }
                        CardBox(Modifier.weight(1f).height(118.dp), color = C.NoteColors[0], onClick = { if (pad != null) vm.openNote = pad.id else { vm.tab = "tasks" } }) {
                            Column {
                                Text("메모장" + (pad?.let { " · ${it.title}" } ?: ""), style = T.Tiny.copy(color = C.NoteInk[0]), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Spacer(Modifier.height(4.dp))
                                Text(pad?.let { if (it.body.isNotBlank()) it.body else it.text }?.ifBlank { "비어 있어요" } ?: "아직 없어요", style = T.Small.copy(color = Color(0xFF3B3A36)), maxLines = 4, overflow = TextOverflow.Ellipsis)
                            }
                        }
                        CardBox(Modifier.weight(1f).height(118.dp), onClick = { vm.runEffect(com.adeccokorea.omoki.assistant.Effect.OpenUrl("https://mail.google.com/"), act) }) {
                            Column {
                                Text(if (st.account.signedIn) "안 읽은 메일 ${st.unread}" else "메일", style = T.Title)
                                Spacer(Modifier.height(4.dp))
                                Text(if (!st.account.signedIn) "로그인하면 보여요" else st.mails.firstOrNull()?.subject ?: "새 메일이 없어요 📭", style = T.Small, maxLines = 3, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                if (st.syncError.isNotBlank() && st.account.signedIn) item {
                    Text("⚠️ ${st.syncError}", style = T.Tiny.copy(color = C.Warn), modifier = Modifier.padding(horizontal = 4.dp))
                }
            }
        }
        InputBar(input, { input = it }, onSend = { vm.quick(input, act); input = "" }, onMic = { MicBus.request?.invoke() },
            hint = "오목이에게 말하기 · 내일 3시 회의…", modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
    }
}

private fun greeting(now: Long, name: String, left: Int, next: Pair<Long, String>?, focusing: Boolean): String {
    val h = Kt.ldt(now).hour
    val hi = when (h) { in 5..10 -> "좋은 아침이에요"; in 11..13 -> "점심은 드셨어요"; in 14..17 -> "오후도 힘내요"; in 18..21 -> "오늘도 수고 많았어요"; else -> "늦게까지 고생 많아요" }
    val who = if (name.isNotBlank()) ", ${name}님" else ""
    val parts = ArrayList<String>()
    if (focusing) parts.add("지금은 집중 시간! 방해하지 않을게요.")
    if (next != null) { val m = next.first; parts.add(if (m < 60) "${m}분 뒤 '${next.second}'이(가) 있어요." else "다음 일정은 '${next.second}'예요.") }
    parts.add(if (left == 0) "오늘 할 일은 다 끝냈어요! 👏" else "할 일이 ${left}개 남았어요.")
    return "$hi$who! " + parts.joinToString(" ")
}

@Composable
private fun SyncChip(st: AppState, onClick: () -> Unit) {
    val label = when {
        !st.account.signedIn -> "로그인 전"
        st.syncing -> "동기화 중…"
        st.syncError.isNotBlank() -> "연결 확인"
        else -> "PC와 연결됨"
    }
    val color = if (st.syncError.isNotBlank() && st.account.signedIn) C.Warn else if (st.account.signedIn) C.Accent else C.Sub
    Box(Modifier.clip(RoundedCornerShape(999.dp)).background(C.Card).border(1.dp, C.Line, RoundedCornerShape(999.dp)).press(onClick = onClick).padding(horizontal = 10.dp, vertical = 5.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(6.dp).clip(RoundedCornerShape(3.dp)).background(color))
            Spacer(Modifier.width(6.dp))
            Text(label, style = T.Tiny.copy(color = color))
        }
    }
}

@Composable
private fun FocusCard(until: Long, total: Int, now: Long, onStop: () -> Unit) {
    var t by remember { mutableLongStateOf(now) }
    LaunchedEffect(until) { while (t < until) { delay(1000); t = System.currentTimeMillis() } }
    val leftS = ((until - t) / 1000).coerceAtLeast(0)
    val frac by animateFloatAsState((leftS / (total * 60f)).coerceIn(0f, 1f), tween(900), label = "f")
    CardBox(color = C.AccentDeep) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(64.dp), contentAlignment = Alignment.Center) {
                Canvas(Modifier.size(64.dp)) {
                    drawArc(Color(0x33FFFFFF), 0f, 360f, false, style = Stroke(7f))
                    drawArc(Color.White, -90f, 360f * frac, false, style = Stroke(7f, cap = StrokeCap.Round))
                }
                Text("%d:%02d".format(leftS / 60, leftS % 60), style = T.Title.copy(color = Color.White))
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text("집중하는 중 🔥", style = T.Title.copy(color = Color.White))
                Text("${Kt.hm(until)}에 끝나요. 알림은 조용히 모아 둘게요.", style = T.Small.copy(color = Color(0xCCFFFFFF)))
            }
            Text("그만", style = T.Tiny.copy(color = Color.White), modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(Color(0x33FFFFFF)).press(onClick = onStop).padding(horizontal = 12.dp, vertical = 8.dp))
        }
    }
}

/** 마이크 버튼 → MainActivity 의 음성 인식 */
object MicBus { var request: (() -> Unit)? = null }
