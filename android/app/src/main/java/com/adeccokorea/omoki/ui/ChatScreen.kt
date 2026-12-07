package com.adeccokorea.omoki.ui

import android.app.Activity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ContentCopy
import androidx.compose.material.icons.rounded.DeleteSweep
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.adeccokorea.omoki.data.AppState
import com.adeccokorea.omoki.data.ChatMsg
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Store
import java.time.LocalTime

private val Suggest = listOf("브리핑해줘", "오늘 일정 뭐야", "할 일 뭐 남았어", "다음 회의 언제야", "메모장에 적어줘", "25분 집중", "점심 뭐 먹지", "퇴근까지 얼마나 남았어", "뭐 할 수 있어?")

@Composable
fun ChatScreen(st: AppState, vm: AppVm) {
    val act = LocalContext.current as? Activity
    var input by remember { mutableStateOf("") }
    val list = rememberLazyListState()
    val msgs = st.chat
    LaunchedEffect(msgs.size, vm.thinking) { if (msgs.isNotEmpty()) list.animateScrollToItem(msgs.size + 1) }

    Column(Modifier.fillMaxSize()) {
        Row(Modifier.statusBarsPadding().padding(start = 20.dp, end = 12.dp, top = 12.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Bird(40.dp, vm.mood)
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text("오목이와 대화", style = T.H2)
                Text(if (vm.thinking) "생각하는 중…" else "PC 오목이와 같은 할 일·메모를 써요", style = T.Tiny)
            }
            if (msgs.isNotEmpty()) Box(Modifier.size(44.dp).clip(CircleShape).press { Store.clearChat() }, contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.DeleteSweep, contentDescription = "대화 지우기", tint = C.Sub)
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(C.Line))
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), state = list, contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            item {
                if (msgs.isEmpty()) Welcome(vm) { vm.send(it, act) }
            }
            items(msgs, key = { it.id }) { m -> MsgItem(m, st, vm, act) }
            item {
                if (vm.thinking) Typing()
            }
        }
        val slashItems = if (slashOpen(input)) slashFilter(vm.ast.slashList(), input.drop(1)) else emptyList()
        val pick: (com.adeccokorea.omoki.assistant.Assistant.SlashItem) -> Unit = { it -> if (it.s.endsWith(" ")) input = it.s else { vm.send(it.s, act); input = "" } }
        AnimatedVisibility(slashItems.isNotEmpty(), enter = fadeIn(tween(140)) + slideInVertically(tween(180)) { it / 6 }, exit = androidx.compose.animation.fadeOut(tween(100))) {
            SlashMenu(slashItems, input.drop(1), Modifier.padding(horizontal = 12.dp, vertical = 4.dp), onPick = pick)
        }
        if (slashItems.isEmpty()) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Pill("/ 명령 목록", color = C.AccentSoft, textColor = C.Accent, border = C.AccentSoft) { input = "/" }
            Suggest.forEach { s -> Pill(s) { vm.send(s, act) } }
        }
        InputBar(input, { input = it }, onSend = { if (slashItems.isNotEmpty()) pick(slashItems[0]) else { vm.send(input, act); input = "" } }, onMic = { MicBus.request?.invoke() },
            hint = "오목이에게 말하기 · / 명령 목록",
            modifier = Modifier.padding(start = 12.dp, end = 12.dp, top = 6.dp, bottom = 10.dp))
    }
}

@Composable
private fun Welcome(vm: AppVm, onPick: (String) -> Unit) {
    val h = LocalTime.now().hour
    Column(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Bubble(when (h) { in 5..10 -> "좋은 아침이에요! 오늘 브리핑부터 해 드릴까요?"; in 18..23 -> "오늘도 수고 많았어요! 마무리 정리 도와 드릴까요?"; else -> "무엇이든 편하게 말해 주세요. 할 일·일정·메모, 계산·검색까지 도와 드려요!" }, me = false)
        CardBox {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("이렇게 말해 보세요", style = T.Title)
                Spacer(Modifier.height(4.dp))
                vm.ast.helpList().take(10).forEach { (ex, desc) ->
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).press { onPick(ex.split("·").first().trim()) }.padding(vertical = 6.dp)) {
                        Text(ex, style = T.BodyM.copy(color = C.Accent))
                        Text(desc, style = T.Tiny)
                    }
                }
            }
        }
    }
}

@Composable
private fun Typing() {
    val inf = rememberInfiniteTransition(label = "t")
    Row(Modifier.clip(RoundedCornerShape(6.dp, 20.dp, 20.dp, 20.dp)).background(C.Card).border(1.dp, C.Line, RoundedCornerShape(6.dp, 20.dp, 20.dp, 20.dp)).padding(horizontal = 16.dp, vertical = 14.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        repeat(3) { i ->
            val a by inf.animateFloat(0.25f, 1f, infiniteRepeatable(tween(520, delayMillis = i * 140), RepeatMode.Reverse), label = "d$i")
            Box(Modifier.size(7.dp).graphicsLayer { alpha = a; translationY = (1 - a) * 4f }.clip(CircleShape).background(C.Sub))
        }
    }
}

@Composable
private fun MsgItem(m: ChatMsg, st: AppState, vm: AppVm, act: Activity?) {
    var shown by remember { mutableStateOf(m.at < System.currentTimeMillis() - 3000) }
    LaunchedEffect(Unit) { shown = true }
    AnimatedVisibility(shown, enter = fadeIn(tween(220)) + slideInVertically(tween(260)) { it / 3 }) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = if (m.me) Alignment.End else Alignment.Start) {
            Bubble(m.text, m.me, Modifier.widthIn(max = 300.dp))
            m.card?.let { c -> Spacer(Modifier.height(6.dp)); ChatCard(c, m, st, vm, act) }
            Text(Kt.hm(m.at), style = T.Tiny.copy(color = C.Faint), modifier = Modifier.padding(top = 3.dp, start = 4.dp, end = 4.dp))
        }
    }
}

@Composable
private fun ChatCard(c: org.json.JSONObject, m: ChatMsg, st: AppState, vm: AppVm, act: Activity?) {
    val w = Modifier.widthIn(max = 310.dp).fillMaxWidth()
    when (c.optString("type")) {
        "todos" -> {
            val ids = (0 until (c.optJSONArray("ids")?.length() ?: 0)).map { c.getJSONArray("ids").getString(it) }
            val ts = ids.mapNotNull { id -> st.todos.firstOrNull { it.id == id } }
            if (ts.isEmpty()) return
            CardBox(w, pad = PaddingValues(start = 6.dp, end = 12.dp, top = 4.dp, bottom = 4.dp)) {
                Column { ts.forEach { t -> TodoRow(t, onToggle = { Store.toggleTodo(t.id) }, compact = true) } }
            }
        }
        "events" -> {
            val ids = (0 until (c.optJSONArray("ids")?.length() ?: 0)).map { c.getJSONArray("ids").getString(it) }
            val es = ids.mapNotNull { id -> st.events.firstOrNull { it.id == id } }
            if (es.isEmpty()) return
            CardBox(w, pad = PaddingValues(horizontal = 14.dp, vertical = 8.dp)) {
                Column { es.take(8).forEach { e ->
                    if (Kt.dayDiff(e.start, System.currentTimeMillis()) != 0L) Text(Kt.formatWhen(e.start, false), style = T.Tiny.copy(color = C.Accent), modifier = Modifier.padding(top = 4.dp))
                    EventRow(e)
                } }
            }
        }
        "event" -> {
            var start by remember { mutableStateOf(c.optLong("start")) }
            var hasTime by remember { mutableStateOf(c.optBoolean("hasTime")) }
            val done = c.has("done")
            CardBox(w) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(C.AccentSoft).padding(horizontal = 12.dp, vertical = 10.dp)) {
                        Column {
                            Text(if (hasTime) Kt.formatWhen(start, true) + " · 1시간" else Kt.formatWhen(start, false) + " · 시간 고르기", style = T.Tiny.copy(color = C.Accent))
                            Text(c.optString("title"), style = T.BodyM)
                        }
                    }
                    if (done) Text(if (c.optBoolean("done")) "✓ 캘린더에 넣었어요" else "넣지 못했어요", style = T.Small.copy(color = if (c.optBoolean("done")) C.Ok else C.Warn))
                    else {
                        if (!hasTime) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf(9, 10, 11, 13, 14, 15, 16, 17).forEach { h ->
                                Pill("${h}시") { start = Kt.ms(Kt.ld(start).atTime(h, 0)); hasTime = true }
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(RoundedCornerShape(12.dp)).background(if (hasTime) C.Accent else C.Line).press(enabled = hasTime) {
                                vm.addEvent(c.optString("title"), start, c.optInt("minutes", 60), false, m.id)
                            }, contentAlignment = Alignment.Center) { Text("넣기", style = T.BodyM.copy(color = Color.White)) }
                            Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(RoundedCornerShape(12.dp)).border(1.dp, C.Line, RoundedCornerShape(12.dp)).press {
                                hasTime = false
                            }, contentAlignment = Alignment.Center) { Text("시간 바꾸기", style = T.BodyM) }
                        }
                    }
                }
            }
        }
        "choice" -> {
            val opts = c.optJSONArray("options") ?: return
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (i in 0 until opts.length()) {
                    val o = opts.getJSONObject(i)
                    Pill(o.optString("label"), color = if (i == 0) C.Accent else C.Card, textColor = if (i == 0) Color.White else C.Ink, border = if (i == 0) C.Accent else C.Line) {
                        vm.send(o.optString("cmd"), act)
                    }
                }
            }
        }
        "note" -> {
            val n = st.notes.firstOrNull { it.id == c.optString("id") } ?: return
            val ci = n.color.coerceIn(0, C.NoteColors.size - 1)
            CardBox(w, color = C.NoteColors[ci], onClick = { vm.openNote = n.id }) {
                Column { Text(n.title, style = T.Title.copy(color = C.NoteInk[ci])); Text(n.body.takeLast(160).ifBlank { "열어서 보기 ›" }, style = T.Small.copy(color = Color(0xFF3B3A36)), maxLines = 4) }
            }
        }
        "notes" -> {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                st.notes.sortedByDescending { it.updated }.take(6).forEach { n ->
                    val ci = n.color.coerceIn(0, C.NoteColors.size - 1)
                    CardBox(w, color = C.NoteColors[ci], pad = PaddingValues(horizontal = 14.dp, vertical = 10.dp), onClick = { vm.openNote = n.id }) { Text(n.title, style = T.BodyM.copy(color = C.NoteInk[ci])) }
                }
            }
        }
        "copy" -> {
            val v = c.optString("value")
            CardBox(w, pad = PaddingValues(horizontal = 14.dp, vertical = 10.dp), onClick = { act?.let { vm.copy(it, v) } }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(v, style = T.Title.copy(fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace), modifier = Modifier.weight(1f))
                    Icon(Icons.Rounded.ContentCopy, contentDescription = "복사", tint = C.Accent, modifier = Modifier.size(20.dp))
                }
            }
        }
        "link" -> Pill(c.optString("label"), color = C.Accent, textColor = Color.White, border = C.Accent) {
            vm.runEffect(com.adeccokorea.omoki.assistant.Effect.OpenUrl(c.optString("url")), act)
        }
        "help" -> CardBox(w) {
            Column { vm.ast.helpList().forEach { (ex, desc) ->
                Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).press { vm.send(ex.split("·").first().trim(), act) }.padding(vertical = 6.dp)) {
                    Text(ex, style = T.BodyM.copy(color = C.Accent)); Text(desc, style = T.Tiny)
                }
            } }
        }
    }
}
