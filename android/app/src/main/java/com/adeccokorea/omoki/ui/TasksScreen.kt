package com.adeccokorea.omoki.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.NotificationsActive
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material.icons.rounded.StarOutline
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adeccokorea.omoki.data.AppState
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Memo
import com.adeccokorea.omoki.data.Note
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.data.Todo
import com.adeccokorea.omoki.data.newId
import kotlinx.coroutines.launch
import androidx.compose.ui.graphics.asImageBitmap

@Composable
fun TasksScreen(st: AppState, vm: AppVm) {
    var seg by rememberSaveable { mutableStateOf(if (vm.tab == "memos") 1 else 0) }
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.statusBarsPadding().padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = 8.dp)) {
            Text("할 일 · 메모", style = T.H1)
            Spacer(Modifier.height(12.dp))
            Segmented(listOf("할 일", "메모", "메모장"), seg) { seg = it }
        }
        AnimatedContent(seg, transitionSpec = { fadeIn(tween(180)) togetherWith fadeOut(tween(120)) }, label = "seg", modifier = Modifier.weight(1f)) { s ->
            when (s) {
                0 -> TodoList(st)
                1 -> MemoList(st)
                else -> NoteGrid(st, vm)
            }
        }
    }
}

@Composable
fun Segmented(items: List<String>, sel: Int, onSel: (Int) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(C.PaperDeep).padding(4.dp)) {
        val w = maxWidth / items.size
        val x by animateDpAsState(w * sel, spring(dampingRatio = 0.8f, stiffness = 500f), label = "x")
        Box(Modifier.offset(x = x).width(w).height(40.dp).clip(RoundedCornerShape(11.dp)).background(C.Card))
        Row {
            items.forEachIndexed { i, s ->
                val c by animateColorAsState(if (i == sel) C.Ink else C.Sub, label = "c")
                Box(Modifier.weight(1f).height(40.dp).clip(RoundedCornerShape(11.dp)).press { onSel(i) }, contentAlignment = Alignment.Center) {
                    Text(s, style = (if (i == sel) T.BodyM else T.Body).copy(color = c))
                }
            }
        }
    }
}

@Composable
private fun AddBar(hint: String, preview: (String) -> String, onAdd: (String) -> Unit) {
    var text by remember { mutableStateOf("") }
    Column(Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) {
        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(C.Card).border(1.dp, C.Line, RoundedCornerShape(14.dp)).padding(start = 14.dp, end = 6.dp).heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f).padding(vertical = 12.dp)) {
                if (text.isEmpty()) Text(hint, style = T.Body.copy(color = C.Faint))
                BasicTextField(text, { text = it }, textStyle = T.Body, cursorBrush = SolidColor(C.Accent), modifier = Modifier.fillMaxWidth(),
                    keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(imeAction = androidx.compose.ui.text.input.ImeAction.Done),
                    keyboardActions = androidx.compose.foundation.text.KeyboardActions(onDone = { if (text.isNotBlank()) { onAdd(text.trim()); text = "" } }))
            }
            Box(Modifier.size(36.dp).clip(CircleShape).background(if (text.isBlank()) C.Line else C.Accent).press { if (text.isNotBlank()) { onAdd(text.trim()); text = "" } }, contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Add, contentDescription = "추가", tint = Color.White)
            }
        }
        if (text.isNotBlank()) Text("→ " + preview(text), style = T.Tiny.copy(color = C.Accent), modifier = Modifier.padding(start = 6.dp, top = 4.dp))
    }
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalFoundationApi::class)
@Composable
private fun TodoList(st: AppState) {
    var edit by remember { mutableStateOf<Todo?>(null) }
    val groups = st.todos.groupBy { Kt.group(it) }
    Column(Modifier.fillMaxSize()) {
        AddBar("할 일 적기 · 금요일까지 보고서 !", { Kt.todoPreview(it) }) { txt ->
            val p = Kt.parseTodo(txt); Store.addTodo(Todo(title = p.title, due = p.due, hasTime = p.hasTime, pri = p.pri, rep = p.rep, remind = p.remind))
        }
        if (st.todos.isEmpty()) { Empty("할 일이 없어요", "위 칸에 적거나 대화에서 '할 일 추가해줘'라고 해 보세요"); return }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 6.dp, bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Kt.GroupOrder.forEach { g ->
                val list = groups[g].orEmpty().sortedWith(compareBy({ !it.pri }, { it.due ?: Long.MAX_VALUE }, { it.created }))
                if (list.isEmpty()) return@forEach
                item(key = "h_$g") {
                    Row(Modifier.padding(top = 10.dp, bottom = 2.dp, start = 4.dp).animateItem(), verticalAlignment = Alignment.CenterVertically) {
                        Text(g, style = T.Tiny.copy(color = if (g == "밀린 일") C.Warn else C.Sub))
                        Text("  ${list.size}", style = T.Tiny.copy(color = C.Faint))
                        if (g == "완료") { Spacer(Modifier.weight(1f)); Text("정리", style = T.Tiny.copy(color = C.Accent), modifier = Modifier.clip(RoundedCornerShape(8.dp)).press { list.forEach { Store.deleteTodo(it.id) } }.padding(6.dp)) }
                    }
                }
                items(list, key = { it.id }) { t ->
                    val ds = rememberSwipeToDismissBoxState(confirmValueChange = { v -> if (v != SwipeToDismissBoxValue.Settled) { Store.deleteTodo(t.id); true } else false })
                    SwipeToDismissBox(ds, modifier = Modifier.animateItem(), backgroundContent = {
                        Box(Modifier.fillMaxSize().clip(RoundedCornerShape(16.dp)).background(C.Warn).padding(horizontal = 20.dp), contentAlignment = Alignment.CenterEnd) {
                            Icon(Icons.Rounded.Delete, contentDescription = "지우기", tint = Color.White)
                        }
                    }) {
                        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(C.Card).padding(start = 4.dp, end = 10.dp)) {
                            TodoRow(t, onToggle = { Store.toggleTodo(t.id) }, onClick = { edit = t })
                        }
                    }
                }
            }
        }
    }
    edit?.let { t ->
        val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        ModalBottomSheet(onDismissRequest = { edit = null }, sheetState = sheet, containerColor = C.Paper) { TodoEditor(t) { edit = null } }
    }
}

@Composable
private fun TodoEditor(t0: Todo, close: () -> Unit) {
    var title by remember { mutableStateOf(t0.title) }
    var due by remember { mutableStateOf(t0.due) }
    var hasTime by remember { mutableStateOf(t0.hasTime) }
    var pri by remember { mutableStateOf(t0.pri) }
    var remind by remember { mutableStateOf(t0.remind) }
    val today = Kt.today()
    fun keep(d: java.time.LocalDate): Long = if (hasTime && due != null) { val tm = Kt.ldt(due!!); Kt.ms(d.atTime(tm.hour, tm.minute)) } else Kt.ms(d)
    Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 20.dp).padding(bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(C.Card).padding(14.dp)) {
            BasicTextField(title, { title = it }, textStyle = T.H2, cursorBrush = SolidColor(C.Accent), modifier = Modifier.fillMaxWidth())
        }
        Text("언제", style = T.Tiny)
        Row(Modifier.fillMaxWidth().horizontalScrollCompat(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            val opts = listOf("오늘" to today, "내일" to today.plusDays(1), "모레" to today.plusDays(2), "주말" to today.with(java.time.temporal.TemporalAdjusters.nextOrSame(java.time.DayOfWeek.SATURDAY)),
                "다음 주" to today.with(java.time.temporal.TemporalAdjusters.next(java.time.DayOfWeek.MONDAY)))
            opts.forEach { (lab, d) ->
                val on = due != null && Kt.ld(due!!) == d
                Pill(lab, color = if (on) C.Accent else C.Card, textColor = if (on) Color.White else C.Ink, border = if (on) C.Accent else C.Line) { due = keep(d) }
            }
            Pill("날짜 없음", color = if (due == null) C.Accent else C.Card, textColor = if (due == null) Color.White else C.Ink, border = if (due == null) C.Accent else C.Line) { due = null; hasTime = false; remind = false }
        }
        if (due != null) {
            Text("시간", style = T.Tiny)
            Row(Modifier.fillMaxWidth().horizontalScrollCompat(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Pill("시간 없음", color = if (!hasTime) C.Accent else C.Card, textColor = if (!hasTime) Color.White else C.Ink, border = if (!hasTime) C.Accent else C.Line) { hasTime = false; due = Kt.ms(Kt.ld(due!!)); remind = false }
                listOf(9, 10, 11, 13, 14, 15, 16, 17, 18).forEach { h ->
                    val on = hasTime && Kt.ldt(due!!).hour == h && Kt.ldt(due!!).minute == 0
                    Pill("${h}시", color = if (on) C.Accent else C.Card, textColor = if (on) Color.White else C.Ink, border = if (on) C.Accent else C.Line) { due = Kt.ms(Kt.ld(due!!).atTime(h, 0)); hasTime = true }
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            ToggleChip("중요", pri, if (pri) Icons.Rounded.Star else Icons.Rounded.StarOutline, C.Star) { pri = !pri }
            ToggleChip("시간에 알림", remind, Icons.Rounded.NotificationsActive, C.Accent, enabled = hasTime) { remind = !remind }
        }
        if (t0.rep.isNotEmpty()) Text("🔁 ${Kt.formatRep(t0.rep)} 반복", style = T.Small)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.weight(1f).height(50.dp).clip(RoundedCornerShape(14.dp)).border(1.dp, C.Line, RoundedCornerShape(14.dp)).press { Store.deleteTodo(t0.id); close() }, contentAlignment = Alignment.Center) {
                Text("지우기", style = T.BodyM.copy(color = C.Warn))
            }
            Box(Modifier.weight(2f).height(50.dp).clip(RoundedCornerShape(14.dp)).background(C.Accent).press {
                Store.updateTodo(t0.id) { it.copy(title = title.trim().ifEmpty { it.title }, due = due, hasTime = hasTime && due != null, pri = pri, remind = remind && hasTime, notified = false) }; close()
            }, contentAlignment = Alignment.Center) { Text("저장", style = T.BodyM.copy(color = Color.White)) }
        }
    }
}

@Composable
private fun ToggleChip(label: String, on: Boolean, icon: androidx.compose.ui.graphics.vector.ImageVector, tint: Color, enabled: Boolean = true, onClick: () -> Unit) {
    Row(Modifier.clip(RoundedCornerShape(12.dp)).background(if (on) tint.copy(alpha = 0.14f) else C.Card).border(1.dp, if (on) tint else C.Line, RoundedCornerShape(12.dp))
        .press(enabled = enabled, onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = if (on) tint else C.Faint, modifier = Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text(label, style = T.Small.copy(color = if (enabled) C.Ink else C.Faint))
    }
}

@Composable
fun Modifier.horizontalScrollCompat(): Modifier = this.horizontalScroll(androidx.compose.foundation.rememberScrollState())

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MemoList(st: AppState) {
    var editing by remember { mutableStateOf<Memo?>(null) }
    Column(Modifier.fillMaxSize()) {
        AddBar("메모 적기", { "메모로 저장 · " + it.take(30) }) { Store.addMemo(Memo(text = it)) }
        PhotoButtons()
        if (st.memos.isEmpty()) { Empty("메모가 없어요", "PC에서 적은 메모도 여기 같이 보여요"); return }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items(st.memos, key = { it.id }) { m ->
                val ds = rememberSwipeToDismissBoxState(confirmValueChange = { v -> if (v != SwipeToDismissBoxValue.Settled) { Store.deleteMemo(m.id); true } else false })
                SwipeToDismissBox(ds, modifier = Modifier.animateItem(), backgroundContent = {
                    Box(Modifier.fillMaxSize().clip(RoundedCornerShape(16.dp)).background(C.Warn).padding(horizontal = 20.dp), contentAlignment = Alignment.CenterEnd) { Icon(Icons.Rounded.Delete, contentDescription = "지우기", tint = Color.White) }
                }) {
                    CardBox(Modifier.fillMaxWidth(), onClick = { editing = m }) {
                        Column {
                            m.photoId?.let { PhotoThumb(it); if (m.text.isNotBlank()) Spacer(Modifier.height(8.dp)) }
                            if (m.img == "pc" && m.text.isBlank()) Text("📷 PC에서 캡처한 화면 (PC에서 보기)", style = T.Body.copy(color = C.Sub))
                            if (m.text.isNotBlank()) Text(m.text, style = T.Body, maxLines = 6, overflow = TextOverflow.Ellipsis)
                            Spacer(Modifier.height(6.dp))
                            Text(Kt.formatWhen(m.created, true).ifEmpty { Kt.mdw(m.created) }, style = T.Tiny.copy(color = C.Faint))
                        }
                    }
                }
            }
        }
    }
    editing?.let { m ->
        EditDialog("메모 고치기", m.text, onDelete = { Store.deleteMemo(m.id); editing = null }, onClose = { editing = null }) { Store.updateMemo(m.id, it); editing = null }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EditDialog(title: String, init: String, onDelete: () -> Unit, onClose: () -> Unit, onSave: (String) -> Unit) {
    var text by remember { mutableStateOf(init) }
    ModalBottomSheet(onDismissRequest = onClose, containerColor = C.Paper, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.navigationBarsPadding().padding(horizontal = 20.dp).padding(bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(title, style = T.Title)
            Box(Modifier.fillMaxWidth().heightIn(min = 140.dp).clip(RoundedCornerShape(14.dp)).background(C.Card).padding(14.dp)) {
                BasicTextField(text, { text = it }, textStyle = T.Body, cursorBrush = SolidColor(C.Accent), modifier = Modifier.fillMaxWidth())
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.weight(1f).height(50.dp).clip(RoundedCornerShape(14.dp)).border(1.dp, C.Line, RoundedCornerShape(14.dp)).press(onClick = onDelete), contentAlignment = Alignment.Center) { Text("지우기", style = T.BodyM.copy(color = C.Warn)) }
                Box(Modifier.weight(2f).height(50.dp).clip(RoundedCornerShape(14.dp)).background(C.Accent).press { onSave(text.trim()) }, contentAlignment = Alignment.Center) { Text("저장", style = T.BodyM.copy(color = Color.White)) }
            }
        }
    }
}

@Composable
private fun NoteGrid(st: AppState, vm: AppVm) {
    val notes = st.notes.sortedWith(compareBy({ it.id != Note.PAD_ID }, { -it.updated }))
    LazyVerticalStaggeredGrid(StaggeredGridCells.Fixed(2), Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, top = 10.dp, bottom = 24.dp),
        verticalItemSpacing = 12.dp, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        items(notes, key = { it.id }) { n ->
            val ci = (if (n.color == 0 && n.id != Note.PAD_ID) (n.id.hashCode() and 0x7fffffff) % C.NoteColors.size else n.color).coerceIn(0, C.NoteColors.size - 1)
            CardBox(Modifier.fillMaxWidth().heightIn(min = 130.dp).animateItem(), color = C.NoteColors[ci], onClick = { vm.openNote = n.id }) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(n.title, style = T.Title.copy(color = C.NoteInk[ci]), maxLines = 2, overflow = TextOverflow.Ellipsis)
                    if (n.body.isNotBlank()) Text(n.body, style = T.Small.copy(color = Color(0xFF3B3A36)), maxLines = 8, overflow = TextOverflow.Ellipsis)
                    if (n.id == Note.PAD_ID) Text("PC 바탕화면 메모", style = T.Tiny.copy(color = C.NoteInk[ci].copy(alpha = 0.7f)))
                }
            }
        }
        item(key = "add") {
            Box(Modifier.fillMaxWidth().height(130.dp).clip(RoundedCornerShape(18.dp)).border(1.5.dp, Color(0xFFC9C2B6), RoundedCornerShape(18.dp)).press {
                val id = newId().take(12); Store.upsertNote(id, ""); vm.openNote = id
            }, contentAlignment = Alignment.Center) { Text("＋ 새 메모장", style = T.Body.copy(color = C.Sub)) }
        }
    }
}


/** 사진 찍기 · 고르기 → 사진 메모 (PC에서도 보여요) */
@Composable
private fun PhotoButtons() {
    val ctx = androidx.compose.ui.platform.LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    val take = { uri: android.net.Uri ->
        busy = true
        scope.launch {
            val id = com.adeccokorea.omoki.data.Photos.fromUri(ctx, uri)
            busy = false
            if (id != null) Store.addMemo(Memo(text = "", img = "c:$id"))
        }
    }
    val pick = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia()) { u -> if (u != null) take(u) }
    var shotUri by remember { mutableStateOf<android.net.Uri?>(null) }
    val camera = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.TakePicture()) { ok -> val u = shotUri; if (ok && u != null) take(u) }
    Row(Modifier.padding(horizontal = 20.dp).padding(bottom = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Pill("📷 사진 찍기") {
            val dir = java.io.File(ctx.cacheDir, "shots").apply { mkdirs() }
            val f = java.io.File(dir, "shot_${System.currentTimeMillis()}.jpg")
            val u = androidx.core.content.FileProvider.getUriForFile(ctx, ctx.packageName + ".files", f)
            shotUri = u; try { camera.launch(u) } catch (_: Exception) { }
        }
        Pill("🖼 사진 고르기") { pick.launch(androidx.activity.result.PickVisualMediaRequest(androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly)) }
        if (busy) Text("올리는 중…", style = T.Tiny.copy(color = C.Accent))
    }
}

@Composable
fun PhotoThumb(id: String) {
    var full by remember { mutableStateOf(false) }
    val bmp by androidx.compose.runtime.produceState<android.graphics.Bitmap?>(null, id) {
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            com.adeccokorea.omoki.data.Photos.ensure(id)?.let { android.graphics.BitmapFactory.decodeFile(it.path) }
        }
    }
    val b = bmp
    if (b == null) {
        Box(Modifier.fillMaxWidth().height(120.dp).clip(RoundedCornerShape(12.dp)).background(C.PaperDeep), contentAlignment = Alignment.Center) {
            Text("📷 사진 불러오는 중… (6시간이 지나면 찍은 휴대폰에서만 보여요)", style = T.Tiny)
        }
    } else {
        androidx.compose.foundation.Image(b.asImageBitmap(), contentDescription = "사진 메모", contentScale = androidx.compose.ui.layout.ContentScale.Crop,
            modifier = Modifier.fillMaxWidth().height(200.dp).clip(RoundedCornerShape(12.dp)).press { full = true })
        if (full) androidx.compose.ui.window.Dialog(onDismissRequest = { full = false }, properties = androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
            Box(Modifier.fillMaxSize().background(Color(0xF0000000)).press { full = false }, contentAlignment = Alignment.Center) {
                androidx.compose.foundation.Image(b.asImageBitmap(), contentDescription = "사진", contentScale = androidx.compose.ui.layout.ContentScale.Fit, modifier = Modifier.fillMaxWidth())
            }
        }
    }
}
