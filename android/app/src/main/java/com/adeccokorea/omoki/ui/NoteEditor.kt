package com.adeccokorea.omoki.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material.icons.rounded.Share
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Note
import com.adeccokorea.omoki.data.Store
import kotlinx.coroutines.delay
import androidx.lifecycle.compose.collectAsStateWithLifecycle

/** 메모장 한 장 (적는 대로 저장, PC 바탕화면 메모장과 실시간으로 맞춤) */
@Composable
fun NoteEditor(id: String, vm: AppVm, onClose: () -> Unit) {
    val ctx = LocalContext.current
    val st by Store.state.collectAsStateCompat()
    val note = st.notes.firstOrNull { it.id == id }
    var text by remember(id) { mutableStateOf(note?.text ?: "") }
    var dirty by remember { mutableStateOf(false) }
    var confirmDel by remember { mutableStateOf(false) }
    // 다른 기기에서 바뀌면 (내가 안 고치는 중일 때) 따라감
    LaunchedEffect(note?.u) { if (!dirty && note != null && note.text != text) text = note.text }
    LaunchedEffect(text) { if (dirty) { delay(700); Store.upsertNote(id, text); dirty = false } }
    val ci0 = (note?.color ?: 0).let { c -> if (c == 0 && id != Note.PAD_ID) (id.hashCode() and 0x7fffffff) % C.NoteColors.size else c }.coerceIn(0, C.NoteColors.size - 1)
    val bg by animateColorAsState(C.NoteColors[ci0], label = "bg")
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { if (text.isEmpty()) { delay(250); try { focus.requestFocus() } catch (_: Exception) { } } }
    val close = { if (dirty) Store.upsertNote(id, text); if (text.isBlank() && id != Note.PAD_ID) Store.deleteNote(id); onClose() }
    BackHandler { close() }

    Column(Modifier.fillMaxSize().background(bg).statusBarsPadding().navigationBarsPadding().imePadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(44.dp).clip(CircleShape).press { close() }, contentAlignment = Alignment.Center) { Icon(Icons.AutoMirrored.Rounded.ArrowBack, "닫기", tint = C.NoteInk[ci0]) }
            Column(Modifier.weight(1f)) {
                Text(if (id == Note.PAD_ID) "바탕화면 메모장" else "메모장", style = T.Tiny.copy(color = C.NoteInk[ci0]))
                Text(if (dirty) "저장하는 중…" else "PC와 같이 보여요 · " + (note?.let { Kt.formatWhen(it.updated, true) } ?: ""), style = T.Tiny.copy(color = C.NoteInk[ci0].copy(alpha = 0.7f)))
            }
            Box(Modifier.size(44.dp).clip(CircleShape).press { vm.runEffect(com.adeccokorea.omoki.assistant.Effect.Share(text, null), ctx as? android.app.Activity) }, contentAlignment = Alignment.Center) {
                Icon(Icons.Rounded.Share, "보내기", tint = C.NoteInk[ci0])
            }
            if (id != Note.PAD_ID) Box(Modifier.size(44.dp).clip(CircleShape).press { confirmDel = true }, contentAlignment = Alignment.Center) { Icon(Icons.Rounded.Delete, "지우기", tint = C.NoteInk[ci0]) }
        }
        Row(Modifier.padding(horizontal = 20.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            C.NoteColors.forEachIndexed { i, c ->
                Box(Modifier.size(26.dp).clip(CircleShape).background(c).border(if (i == ci0) 2.dp else 1.dp, if (i == ci0) C.NoteInk[i] else Color(0x22000000), CircleShape).press { Store.setNoteColor(id, i) })
            }
        }
        if (confirmDel) Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 6.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(12.dp)).background(Color(0x14000000)).padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("이 메모장을 지울까요? PC에서도 지워져요.", style = T.Small.copy(color = C.Ink), modifier = Modifier.weight(1f))
            Text("취소", style = T.BodyM.copy(color = C.Sub), modifier = Modifier.press { confirmDel = false }.padding(8.dp))
            Text("지우기", style = T.BodyM.copy(color = C.Warn), modifier = Modifier.press { Store.deleteNote(id); onClose() }.padding(8.dp))
        }
        Box(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 22.dp, vertical = 10.dp)) {
            if (text.isEmpty()) Text("첫 줄이 제목이 돼요.\n적는 대로 저장돼요.", style = T.Body.copy(color = C.NoteInk[ci0].copy(alpha = 0.5f)))
            BasicTextField(text, { text = it; dirty = true }, textStyle = T.Body.copy(color = Color(0xFF2B2A27), lineHeight = T.Body.lineHeight), cursorBrush = SolidColor(C.NoteInk[ci0]),
                modifier = Modifier.fillMaxWidth().focusRequester(focus))
        }
        Spacer(Modifier.width(1.dp))
    }
}

@Composable
fun <T> kotlinx.coroutines.flow.StateFlow<T>.collectAsStateCompat(): androidx.compose.runtime.State<T> = this.collectAsStateWithLifecycle()
