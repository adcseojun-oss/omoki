package com.adeccokorea.omoki.widget

import android.content.Context
import android.content.Intent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.action.clickable
import androidx.glance.appwidget.CheckBox
import androidx.glance.appwidget.CheckboxDefaults
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.lazy.items
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextDecoration
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.adeccokorea.omoki.MainActivity
import com.adeccokorea.omoki.QuickActivity
import com.adeccokorea.omoki.R
import com.adeccokorea.omoki.data.AppState
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Note
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.data.Todo
import com.adeccokorea.omoki.data.Weather
import com.adeccokorea.omoki.work.Reminders
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

private val Paper = Color(0xFFF6F4EF); private val Ink = Color(0xFF1E2226); private val Sub = Color(0xFF5F625F)
private val Accent = Color(0xFF2F5D8A); private val Warn = Color(0xFFB4553F); private val White = Color.White
private val NoteBg = Color(0xFFFFF6D6); private val NoteInk = Color(0xFF7A5C12); private val Soft = Color(0xFFEEF3F8)
private fun cp(c: Color) = ColorProvider(c)
private fun ts(size: Int, c: Color = Ink, bold: Boolean = false, strike: Boolean = false) =
    TextStyle(color = cp(c), fontSize = size.sp, fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal, textDecoration = if (strike) TextDecoration.LineThrough else null)

object Widgets {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val all: List<GlanceAppWidget> by lazy { listOf(TodayWidget(), TodoWidget(), NextWidget(), CountWidget(), QuickWidget(), NoteWidget(), BarWidget(), BirdWidget(), WeekWidget(), MailWidget(), NotesWidget(), FocusWidget()) }
    suspend fun updateAll(ctx: Context) {
        val m = GlanceAppWidgetManager(ctx)
        for (w in all) { try { m.getGlanceIds(w.javaClass).forEach { w.update(ctx, it) } } catch (_: Exception) { } }
    }
    fun updateAllAsync(ctx: Context) { scope.launch { updateAll(ctx.applicationContext) } }
}

fun todayList(st: AppState): List<Todo> {
    val today = Kt.today()
    return st.todos.filter { !it.done && (Kt.group(it) == "오늘" || Kt.group(it) == "밀린 일") || (it.done && it.doneAt != null && Kt.ld(it.doneAt) == today && it.due != null && !Kt.ld(it.due).isAfter(today)) }
        .sortedWith(compareBy({ it.done }, { !it.pri }, { it.due ?: Long.MAX_VALUE }))
}

private fun open(ctx: Context, tab: String = "today", note: String? = null) = actionStartActivity(
    Intent(ctx, MainActivity::class.java).putExtra("tab", tab).apply { if (note != null) putExtra("note", note) }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))

class ToggleTodo : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        Store.init(context)
        val id = parameters[KEY] ?: return
        Store.toggleTodo(id)
        Widgets.updateAll(context)
        Reminders.syncSoon(context)
    }
    companion object { val KEY = ActionParameters.Key<String>("id") }
}

@Composable
private fun TodoLine(t: Todo, size: Int = 14) {
    Row(GlanceModifier.fillMaxWidth().padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        CheckBox(checked = t.done, onCheckedChange = actionRunCallback<ToggleTodo>(actionParametersOf(ToggleTodo.KEY to t.id)),
            colors = CheckboxDefaults.colors(checkedColor = cp(Accent), uncheckedColor = cp(Color(0xFFB9B2A6))))
        Text((if (t.pri && !t.done) "★ " else "") + t.title, style = ts(size, if (t.done) Color(0xFF8A8C88) else Ink, strike = t.done), maxLines = 1, modifier = GlanceModifier.defaultWeight())
        val w = if (t.hasTime) Kt.hm(t.due!!) else if (Kt.group(t) == "밀린 일") "밀림" else ""
        if (w.isNotEmpty() && !t.done) Text(w, style = ts(11, if (Kt.group(t) == "밀린 일") Warn else Sub))
    }
}

// ---------- 오늘 한눈에 (4×4) ----------
class TodayWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val now = System.currentTimeMillis()
            val w = Weather.cur
            val evs = st.events.filter { !it.allDay && it.end > now && Kt.dayDiff(it.start, now) <= 0L }.sortedBy { it.start }
            val todos = todayList(st)
            Column(GlanceModifier.fillMaxSize().cornerRadius(24.dp).background(White).padding(14.dp)) {
                Row(GlanceModifier.fillMaxWidth().clickable(open(context)), verticalAlignment = Alignment.CenterVertically) {
                    Image(ImageProvider(R.drawable.bird_icon), "오목이", GlanceModifier.size(26.dp))
                    Spacer(GlanceModifier.width(6.dp))
                    Text(Kt.mdw(now), style = ts(15, bold = true), modifier = GlanceModifier.defaultWeight())
                    if (w != null) Text("${w.emoji} ${w.temp}°", style = ts(12, Sub))
                }
                Spacer(GlanceModifier.height(8.dp))
                if (evs.isEmpty()) Text(if (st.account.signedIn) "오늘 남은 일정이 없어요" else "로그인하면 일정이 보여요", style = ts(12, Sub))
                evs.take(2).forEach { e ->
                    Row(GlanceModifier.fillMaxWidth().cornerRadius(10.dp).background(Soft).padding(horizontal = 10.dp, vertical = 6.dp).clickable(open(context)), verticalAlignment = Alignment.CenterVertically) {
                        Text(Kt.hm(e.start), style = ts(13, Accent, bold = true))
                        Spacer(GlanceModifier.width(8.dp))
                        Text(e.title, style = ts(13), maxLines = 1, modifier = GlanceModifier.defaultWeight())
                        Text(untilText(e.start, e.end, now), style = ts(11, Accent))
                    }
                    Spacer(GlanceModifier.height(4.dp))
                }
                Spacer(GlanceModifier.height(4.dp))
                Text("할 일 ${todos.count { !it.done }}개 남음", style = ts(12, Sub, bold = true))
                LazyColumn(GlanceModifier.defaultWeight().fillMaxWidth()) { items(todos.take(12), itemId = { it.id.hashCode().toLong() }) { t -> TodoLine(t, 13) } }
                Text("안 읽은 메일 ${st.unread} · 메모장 ${st.notes.size}", style = ts(11, Sub), modifier = GlanceModifier.clickable(open(context, "tasks")))
            }
        }
    }
}
class TodayWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = TodayWidget() }

// ---------- 할 일 (4×2) ----------
class TodoWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val todos = todayList(st)
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(White).padding(horizontal = 12.dp, vertical = 10.dp)) {
                Row(GlanceModifier.fillMaxWidth().clickable(open(context, "tasks")), verticalAlignment = Alignment.CenterVertically) {
                    Text("오늘 할 일", style = ts(14, bold = true), modifier = GlanceModifier.defaultWeight())
                    Text(if (todos.none { !it.done }) "다 했어요 🎉" else "${todos.count { !it.done }}개 남음", style = ts(12, Sub))
                    Spacer(GlanceModifier.width(8.dp))
                    Box(GlanceModifier.size(26.dp).cornerRadius(13.dp).background(Accent).clickable(actionStartActivity(Intent(context, QuickActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))), contentAlignment = Alignment.Center) {
                        Text("+", style = ts(16, White, bold = true))
                    }
                }
                if (todos.isEmpty()) Text("오늘 할 일이 없어요. + 로 적어 보세요", style = ts(12, Sub), modifier = GlanceModifier.padding(top = 8.dp))
                LazyColumn(GlanceModifier.fillMaxSize()) { items(todos.take(15), itemId = { it.id.hashCode().toLong() }) { t -> TodoLine(t) } }
            }
        }
    }
}
class TodoWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = TodoWidget() }

// ---------- 다음 일정 (2×2) ----------
class NextWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val now = System.currentTimeMillis()
            val up = st.events.filter { !it.allDay && it.end > now }.sortedBy { it.start }
            val e = up.firstOrNull(); val e2 = up.getOrNull(1)
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(White).padding(12.dp).clickable(open(context))) {
                Text("다음 일정", style = ts(11, Accent, bold = true))
                if (e == null) { Spacer(GlanceModifier.height(6.dp)); Text(if (st.account.signedIn) "남은 일정이 없어요" else "로그인해 주세요", style = ts(13, Sub)) }
                else {
                    val d = Kt.dayDiff(e.start, now)
                    Text(if (e.start <= now) "진행 중" else Kt.hm(e.start), style = ts(26, bold = true))
                    if (e.start > now) Text(untilText(e.start, e.end, now), style = ts(12, Accent, bold = true))
                    if (d > 0) Text(Kt.formatWhen(e.start, false), style = ts(11, Sub))
                    Text(e.title, style = ts(13), maxLines = 2)
                    Spacer(GlanceModifier.defaultWeight())
                    if (e2 != null) Text("그다음 ${if (Kt.dayDiff(e2.start, now) == 0L) Kt.hm(e2.start) else Kt.formatWhen(e2.start, true)}", style = ts(11, Sub), maxLines = 1)
                }
            }
        }
    }
}
class NextWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = NextWidget() }

// ---------- 남은 할 일 (2×2) ----------
class CountWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val left = todayList(st).filter { !it.done }
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(White).padding(12.dp).clickable(open(context, "tasks"))) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("할 일", style = ts(11, Accent, bold = true), modifier = GlanceModifier.defaultWeight())
                    Image(ImageProvider(if (left.isEmpty()) R.drawable.bird_flap4 else R.drawable.bird_blink1), "오목이", GlanceModifier.size(30.dp))
                }
                Text(if (left.isEmpty()) "0" else left.size.toString(), style = ts(36, bold = true))
                Text(if (left.isEmpty()) "오늘 다 했어요!" else "개 남았어요", style = ts(12, Sub))
                Spacer(GlanceModifier.defaultWeight())
                left.firstOrNull()?.let { Text("다음: ${it.title}", style = ts(11, Sub), maxLines = 1) }
            }
        }
    }
}
class CountWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = CountWidget() }

// ---------- 빠른 입력 (4×2) ----------
class QuickWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        provideContent {
            val quick = actionStartActivity(Intent(context, QuickActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(Accent).padding(14.dp)) {
                Row(GlanceModifier.fillMaxWidth().clickable(quick), verticalAlignment = Alignment.CenterVertically) {
                    Image(ImageProvider(R.drawable.bird_icon), "오목이", GlanceModifier.size(28.dp))
                    Spacer(GlanceModifier.width(8.dp))
                    Column(GlanceModifier.defaultWeight()) {
                        Text("오목이에게", style = ts(14, White, bold = true))
                        Text("\"내일 3시 회의\" · \"메모장에 적어줘\"", style = ts(12, Color(0xCCFFFFFF)), maxLines = 1)
                    }
                }
                Spacer(GlanceModifier.defaultWeight())
                Row(GlanceModifier.fillMaxWidth()) {
                    Box(GlanceModifier.defaultWeight().height(44.dp).cornerRadius(12.dp).background(White)
                        .clickable(actionStartActivity(Intent(context, MainActivity::class.java).putExtra("mic", true).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP))), contentAlignment = Alignment.Center) {
                        Text("🎙 말하기", style = ts(13, Accent, bold = true))
                    }
                    Spacer(GlanceModifier.width(8.dp))
                    Box(GlanceModifier.defaultWeight().height(44.dp).cornerRadius(12.dp).background(Color(0x33FFFFFF)).clickable(quick), contentAlignment = Alignment.Center) {
                        Text("✏️ 적기", style = ts(13, White, bold = true))
                    }
                    Spacer(GlanceModifier.width(8.dp))
                    Box(GlanceModifier.defaultWeight().height(44.dp).cornerRadius(12.dp).background(Color(0x33FFFFFF)).clickable(open(context, "today", Note.PAD_ID)), contentAlignment = Alignment.Center) {
                        Text("📝 메모장", style = ts(13, White, bold = true))
                    }
                }
            }
        }
    }
}
class QuickWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = QuickWidget() }

// ---------- 메모장 (3×2) ----------
class NoteWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val n = st.notes.firstOrNull { it.id == Note.PAD_ID } ?: st.notes.maxByOrNull { it.updated }
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(NoteBg).padding(14.dp).clickable(open(context, "today", n?.id ?: Note.PAD_ID))) {
                Text("메모장 · " + (n?.title ?: "바탕화면 메모장"), style = ts(12, NoteInk, bold = true), maxLines = 1)
                Spacer(GlanceModifier.height(6.dp))
                Text((n?.body?.ifBlank { null } ?: n?.text)?.ifBlank { "눌러서 적기" } ?: "눌러서 적기", style = ts(13, Color(0xFF3B3A36)), maxLines = 7)
            }
        }
    }
}
class NoteWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = NoteWidget() }

// ---------- 공통: 남은 시간 글 ----------
fun untilText(start: Long, end: Long, now: Long = System.currentTimeMillis()): String {
    if (start <= now && end > now) return "진행 중"
    val m = (start - now) / 60000
    return when { m < 1 -> "곧 시작"; m < 60 -> "${m}분 뒤"; Kt.dayDiff(start, now) == 0L -> "${m / 60}시간 ${m % 60}분 뒤"; else -> Kt.formatWhen(start, true) }
}
private fun gmail(ctx: Context) = actionStartActivity(
    (ctx.packageManager.getLaunchIntentForPackage("com.google.android.gm") ?: Intent(Intent.ACTION_VIEW, android.net.Uri.parse("https://mail.google.com/"))).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))

// ---------- 한 줄 (4×1) ----------
class BarWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val now = System.currentTimeMillis(); val w = Weather.cur
            val e = st.events.filter { !it.allDay && it.end > now }.minByOrNull { it.start }
            Row(GlanceModifier.fillMaxSize().cornerRadius(20.dp).background(White).padding(horizontal = 12.dp).clickable(open(context)), verticalAlignment = Alignment.CenterVertically) {
                Image(ImageProvider(R.drawable.bird_icon), "오목이", GlanceModifier.size(24.dp))
                Spacer(GlanceModifier.width(8.dp))
                Text(Kt.mdw(now).replace("요일", "") + (w?.let { " · ${it.emoji}${it.temp}°" } ?: ""), style = ts(13, bold = true))
                Spacer(GlanceModifier.width(10.dp))
                Text(if (e == null) "남은 일정 없음" else "${Kt.hm(e.start)} ${e.title}", style = ts(13), maxLines = 1, modifier = GlanceModifier.defaultWeight())
                if (e != null) Text(untilText(e.start, e.end, now), style = ts(12, Accent, bold = true))
            }
        }
    }
}
class BarWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = BarWidget() }

// ---------- 오목이 (2×2) ----------
class BirdWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val now = System.currentTimeMillis(); val h = Kt.ldt(now).hour
            val left = todayList(st).count { !it.done }
            val e = st.events.filter { !it.allDay && it.start > now }.minByOrNull { it.start }
            val hi = when (h) { in 5..10 -> "좋은 아침!"; in 11..13 -> "점심 맛있게!"; in 14..17 -> "오후도 힘내요"; in 18..21 -> "수고했어요"; else -> "푹 쉬어요" }
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(Color(0xFFEEF3F8)).padding(10.dp).clickable(open(context, "chat")), horizontalAlignment = Alignment.CenterHorizontally) {
                Image(ImageProvider(if (left == 0) R.drawable.bird_flap4 else R.drawable.bird_blink1), "오목이", GlanceModifier.size(64.dp))
                Text(hi, style = ts(13, bold = true))
                Text(if (left == 0) "할 일 다 했어요 🎉" else "할 일 ${left}개 남았어요", style = ts(11, Sub))
                if (e != null && e.start - now < 3 * 3600_000L) Text("${untilText(e.start, e.end, now)} ${e.title}", style = ts(11, Accent), maxLines = 1)
            }
        }
    }
}
class BirdWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = BirdWidget() }

// ---------- 이번 주 할 일 (4×3) ----------
class WeekWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val today = Kt.today()
            val end = today.plusDays(7)
            val list = st.todos.filter { !it.done && it.due != null && Kt.ld(it.due).isBefore(end) }.sortedBy { it.due }
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(White).padding(horizontal = 12.dp, vertical = 10.dp)) {
                Row(GlanceModifier.fillMaxWidth().clickable(open(context, "tasks")), verticalAlignment = Alignment.CenterVertically) {
                    Text("일주일 할 일", style = ts(14, bold = true), modifier = GlanceModifier.defaultWeight())
                    Text("${list.size}개", style = ts(12, Sub))
                }
                if (list.isEmpty()) Text("앞으로 일주일 할 일이 없어요", style = ts(12, Sub), modifier = GlanceModifier.padding(top = 8.dp))
                LazyColumn(GlanceModifier.fillMaxSize()) {
                    items(list.take(30), itemId = { it.id.hashCode().toLong() }) { t ->
                        Column {
                            val d = Kt.ld(t.due!!)
                            val prev = list.getOrNull(list.indexOf(t) - 1)
                            if (prev == null || Kt.ld(prev.due!!) != d) {
                                val lab = when { d.isBefore(today) -> "밀린 일"; d == today -> "오늘"; d == today.plusDays(1) -> "내일"; else -> "${d.monthValue}/${d.dayOfMonth} (${Kt.WK[Kt.dow(d)]})" }
                                Text(lab, style = ts(11, if (d.isBefore(today)) Warn else Accent, bold = true), modifier = GlanceModifier.padding(top = 6.dp))
                            }
                            TodoLine(t, 13)
                        }
                    }
                }
            }
        }
    }
}
class WeekWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = WeekWidget() }

// ---------- 안 읽은 메일 (4×2) ----------
class MailWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(White).padding(horizontal = 12.dp, vertical = 10.dp).clickable(gmail(context))) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("✉️ 안 읽은 메일", style = ts(14, bold = true), modifier = GlanceModifier.defaultWeight())
                    Text(if (st.account.signedIn) "${st.unread}통" else "로그인 필요", style = ts(13, Accent, bold = true))
                }
                Spacer(GlanceModifier.height(4.dp))
                if (st.mails.isEmpty()) Text(if (st.account.signedIn) "새 메일이 없어요 📭" else "오목이 앱에서 로그인해 주세요", style = ts(12, Sub))
                st.mails.take(4).forEach { m ->
                    Row(GlanceModifier.fillMaxWidth().padding(vertical = 2.dp)) {
                        Text(m.sender, style = ts(12, Accent, bold = true), maxLines = 1, modifier = GlanceModifier.width(70.dp))
                        Text(m.subject, style = ts(12), maxLines = 1, modifier = GlanceModifier.defaultWeight())
                    }
                }
            }
        }
    }
}
class MailWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = MailWidget() }

// ---------- 메모장 목록 (4×2) ----------
private val NoteBgs = listOf(Color(0xFFFFF6D6), Color(0xFFE3EEF7), Color(0xFFE6F1E8), Color(0xFFFBE8E4), Color(0xFFEFE8F7), Color(0xFFF1EEE8))
class NotesWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val notes = st.notes.sortedWith(compareBy({ it.id != Note.PAD_ID }, { -it.updated }))
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(White).padding(horizontal = 12.dp, vertical = 10.dp)) {
                Row(GlanceModifier.fillMaxWidth().clickable(open(context, "tasks")), verticalAlignment = Alignment.CenterVertically) {
                    Text("📝 메모장", style = ts(14, bold = true), modifier = GlanceModifier.defaultWeight())
                    Text("${notes.size}개", style = ts(12, Sub))
                }
                Spacer(GlanceModifier.height(4.dp))
                if (notes.isEmpty()) Text("메모장이 없어요", style = ts(12, Sub))
                LazyColumn(GlanceModifier.fillMaxSize()) {
                    items(notes.take(20), itemId = { it.id.hashCode().toLong() }) { n ->
                        val ci = (if (n.color == 0 && n.id != Note.PAD_ID) (n.id.hashCode() and 0x7fffffff) % NoteBgs.size else n.color).coerceIn(0, NoteBgs.size - 1)
                        Column(GlanceModifier.fillMaxWidth().padding(vertical = 3.dp)) {
                            Column(GlanceModifier.fillMaxWidth().cornerRadius(12.dp).background(NoteBgs[ci]).padding(horizontal = 10.dp, vertical = 6.dp).clickable(open(context, "today", n.id))) {
                                Text(n.title, style = ts(13, bold = true), maxLines = 1)
                                if (n.body.isNotBlank()) Text(n.body.replace("\n", " · "), style = ts(11, Sub), maxLines = 1)
                            }
                        }
                    }
                }
            }
        }
    }
}
class NotesWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = NotesWidget() }

// ---------- 집중 타이머 (2×2) ----------
class FocusToggle : ActionCallback {
    override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) {
        Store.init(context)
        val on = Store.s.focusUntil > System.currentTimeMillis()
        Store.edit { it.copy(focusUntil = if (on) 0 else System.currentTimeMillis() + it.focusMin * 60_000L) }
        Reminders.schedule(context)
        Widgets.updateAll(context)
    }
}
class FocusWidget : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        Store.init(context)
        provideContent {
            val st by Store.state.collectAsState()
            val now = System.currentTimeMillis(); val on = st.focusUntil > now
            Column(GlanceModifier.fillMaxSize().cornerRadius(22.dp).background(if (on) Color(0xFF1F4469) else White).padding(12.dp)
                .clickable(actionRunCallback<FocusToggle>()), horizontalAlignment = Alignment.CenterHorizontally) {
                Text(if (on) "집중하는 중 🔥" else "집중 타이머", style = ts(12, if (on) White else Accent, bold = true))
                Spacer(GlanceModifier.height(6.dp))
                Text(if (on) Kt.hm(st.focusUntil) else "${st.focusMin}분", style = ts(28, if (on) White else Ink, bold = true))
                Text(if (on) "에 끝나요 · 눌러서 멈추기" else "눌러서 시작", style = ts(11, if (on) Color(0xCCFFFFFF) else Sub))
            }
        }
    }
}
class FocusWidgetReceiver : GlanceAppWidgetReceiver() { override val glanceAppWidget: GlanceAppWidget = FocusWidget() }
