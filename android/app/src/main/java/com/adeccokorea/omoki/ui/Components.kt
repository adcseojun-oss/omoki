package com.adeccokorea.omoki.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowForward
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.Mic
import androidx.compose.material.icons.rounded.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adeccokorea.omoki.R
import com.adeccokorea.omoki.data.CalEvent
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Todo
import kotlinx.coroutines.delay
import kotlin.random.Random

/** 누르면 살짝 작아지는 반응 */
@Composable
fun Modifier.press(enabled: Boolean = true, role: Role = Role.Button, onClick: () -> Unit): Modifier {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val sc by animateFloatAsState(if (pressed) 0.96f else 1f, spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMedium), label = "press")
    return this.graphicsLayer { scaleX = sc; scaleY = sc }.clickable(interactionSource = src, indication = null, enabled = enabled, role = role, onClick = onClick)
}

/** 오목이 (도트 그림, 눈 깜빡임·날갯짓) */
@Composable
fun Bird(size: Dp, mood: String = "", modifier: Modifier = Modifier, sleeping: Boolean = false) {
    var frame by remember { mutableIntStateOf(0) }
    val blink = listOf(R.drawable.bird_blink1, R.drawable.bird_blink2, R.drawable.bird_blink3, R.drawable.bird_blink4, R.drawable.bird_blink3, R.drawable.bird_blink2)
    val flap = listOf(R.drawable.bird_flap1, R.drawable.bird_flap2, R.drawable.bird_flap3, R.drawable.bird_flap4, R.drawable.bird_flap5, R.drawable.bird_flap6, R.drawable.bird_flap7, R.drawable.bird_flap8)
    var res by remember { mutableIntStateOf(R.drawable.bird_blink1) }
    LaunchedEffect(sleeping) {
        if (sleeping) { while (true) { res = R.drawable.bird_nest_sleep1; delay(700); res = R.drawable.bird_nest_sleep2; delay(700) } }
    }
    LaunchedEffect(mood, sleeping) {
        if (sleeping) return@LaunchedEffect
        if (mood.isNotEmpty()) { repeat(2) { for (f in flap) { res = f; delay(55) } }; res = R.drawable.bird_blink1 }
        while (true) {
            delay(2200L + Random.nextLong(2600))
            for (f in blink) { res = f; delay(45) }
            res = R.drawable.bird_blink1
            frame++
        }
    }
    val bob by animateFloatAsState(if (frame % 2 == 0) 0f else -2f, tween(500), label = "bob")
    Image(ImageBitmap.imageResource(res), contentDescription = "오목이", filterQuality = FilterQuality.None,
        modifier = modifier.size(size).graphicsLayer { translationY = bob })
}

@Composable
fun CardBox(modifier: Modifier = Modifier, color: Color = C.Card, radius: Dp = 18.dp, pad: PaddingValues = PaddingValues(16.dp), onClick: (() -> Unit)? = null, content: @Composable () -> Unit) {
    val m = modifier.shadow(1.dp, RoundedCornerShape(radius), ambientColor = Color(0x14000000), spotColor = Color(0x14000000)).clip(RoundedCornerShape(radius)).background(color)
    Box((if (onClick != null) m.press(onClick = onClick) else m).padding(pad)) { content() }
}

@Composable
fun SectionHead(title: String, right: String = "", color: Color = C.Ink, onRight: (() -> Unit)? = null) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = T.Title.copy(color = color), modifier = Modifier.weight(1f))
        if (right.isNotEmpty()) Text(right, style = T.Tiny.copy(color = if (onRight != null) C.Accent else C.Sub), modifier = if (onRight != null) Modifier.clip(RoundedCornerShape(8.dp)).clickable { onRight() }.padding(6.dp) else Modifier)
    }
}

/** 동그란 체크 (눌리면 튀어 오름) */
@Composable
fun CheckDot(checked: Boolean, accent: Color = C.Accent, size: Dp = 22.dp, onToggle: () -> Unit) {
    val haptic = LocalHapticFeedback.current
    val bg by animateColorAsState(if (checked) accent else Color.Transparent, tween(180), label = "bg")
    val sc by animateFloatAsState(if (checked) 1f else 0.4f, spring(dampingRatio = 0.4f, stiffness = Spring.StiffnessMediumLow), label = "sc")
    Box(Modifier.size(44.dp).clip(CircleShape).clickable(role = Role.Checkbox) { haptic.performHapticFeedback(HapticFeedbackType.LongPress); onToggle() }, contentAlignment = Alignment.Center) {
        Box(Modifier.size(size).clip(CircleShape).background(bg).border(1.8.dp, if (checked) accent else Color(0xFFC9C2B6), CircleShape), contentAlignment = Alignment.Center) {
            if (checked) Icon(Icons.Rounded.Check, contentDescription = "완료", tint = Color.White, modifier = Modifier.size(size * 0.72f).scale(sc))
        }
    }
}

@Composable
fun TodoRow(t: Todo, onToggle: () -> Unit, modifier: Modifier = Modifier, compact: Boolean = false, onClick: (() -> Unit)? = null) {
    val alpha by animateFloatAsState(if (t.done) 0.55f else 1f, tween(250), label = "a")
    Row(modifier.fillMaxWidth().heightIn(min = if (compact) 44.dp else 50.dp).then(if (onClick != null) Modifier.clickable { onClick() } else Modifier), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.padding(start = 0.dp)) { CheckDot(t.done, onToggle = onToggle) }
        Column(Modifier.weight(1f).alpha(alpha)) {
            Text(t.title, style = T.Body.copy(color = if (t.done) C.Faint else C.Ink, textDecoration = if (t.done) TextDecoration.LineThrough else null), maxLines = 2, overflow = TextOverflow.Ellipsis)
            val w = Kt.formatWhen(t.due, t.hasTime); val rep = Kt.formatRep(t.rep)
            val late = !t.done && Kt.group(t) == "밀린 일"
            if (!compact && (w.isNotEmpty() || rep.isNotEmpty() || t.remind)) {
                Text(listOfNotNull(w.ifEmpty { null }, rep.ifEmpty { null }, if (t.remind) "🔔" else null).joinToString(" · "), style = T.Tiny.copy(color = if (late) C.Warn else C.Sub))
            }
        }
        if (t.pri) Icon(Icons.Rounded.Star, contentDescription = "중요", tint = C.Star, modifier = Modifier.size(18.dp))
        if (compact) { val w = Kt.formatWhen(t.due, t.hasTime); if (w.isNotEmpty()) Text(w, style = T.Tiny.copy(color = if (Kt.group(t) == "밀린 일" && !t.done) C.Warn else C.Sub), modifier = Modifier.padding(start = 8.dp)) }
        Spacer(Modifier.width(4.dp))
    }
}

@Composable
fun EventRow(e: CalEvent, highlight: Boolean = false) {
    val now = System.currentTimeMillis()
    val mins = (e.start - now) / 60000
    val sub = when {
        e.allDay -> "종일"
        e.start <= now && e.end > now -> "진행 중"
        mins in 0..59 -> "${mins}분 뒤"
        Kt.dayDiff(e.start, now) == 0L -> ""
        else -> Kt.formatWhen(e.start, false)
    }
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(if (e.allDay) "종일" else Kt.hm(e.start), style = T.Num.copy(color = if (highlight) C.Accent else C.Sub), modifier = Modifier.width(54.dp))
        Column(Modifier.weight(1f)) {
            Text(e.title, style = T.BodyM, maxLines = 1, overflow = TextOverflow.Ellipsis)
            val s2 = listOf(sub, e.location).filter { it.isNotBlank() }.joinToString(" · ")
            if (s2.isNotEmpty()) Text(s2, style = T.Tiny, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
fun Pill(text: String, modifier: Modifier = Modifier, color: Color = C.Card, textColor: Color = C.Ink, border: Color = C.Line, onClick: () -> Unit) {
    Box(modifier.clip(RoundedCornerShape(999.dp)).background(color).border(1.dp, border, RoundedCornerShape(999.dp)).press(onClick = onClick).padding(horizontal = 14.dp, vertical = 9.dp)) {
        Text(text, style = T.Small.copy(color = textColor))
    }
}

/** 아래쪽 입력칸 (글·말) */
@Composable
fun InputBar(value: String, onChange: (String) -> Unit, onSend: () -> Unit, onMic: () -> Unit, modifier: Modifier = Modifier, hint: String = "오목이에게 말하기", accent: Color = C.Accent) {
    // 밖에서 글이 바뀌면(명령 목록에서 고르기 등) 커서를 맨 끝으로
    var tfv by remember { mutableStateOf(androidx.compose.ui.text.input.TextFieldValue(value, androidx.compose.ui.text.TextRange(value.length))) }
    if (tfv.text != value) tfv = androidx.compose.ui.text.input.TextFieldValue(value, androidx.compose.ui.text.TextRange(value.length))
    Row(modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(C.Card).border(1.dp, C.Line, RoundedCornerShape(26.dp)).padding(start = 18.dp, end = 6.dp).height(52.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) {
            if (value.isEmpty()) Text(hint, style = T.Body.copy(color = C.Faint), maxLines = 1)
            BasicTextField(tfv, { v -> tfv = v; if (v.text != value) onChange(v.text) }, singleLine = true, textStyle = T.Body, cursorBrush = SolidColor(accent),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send), keyboardActions = KeyboardActions(onSend = { onSend() }), modifier = Modifier.fillMaxWidth())
        }
        val hasText = value.isNotBlank()
        Box(Modifier.size(40.dp).clip(CircleShape).background(accent).press { if (hasText) onSend() else onMic() }, contentAlignment = Alignment.Center) {
            androidx.compose.animation.Crossfade(hasText, label = "send") { on ->
                if (on) Icon(Icons.AutoMirrored.Rounded.ArrowForward, contentDescription = "보내기", tint = Color.White, modifier = Modifier.size(20.dp))
                else Icon(Icons.Rounded.Mic, contentDescription = "말로 하기", tint = Color.White, modifier = Modifier.size(20.dp))
            }
        }
    }
}

@Composable
fun Bubble(text: String, me: Boolean, modifier: Modifier = Modifier, style: TextStyle = T.Body) {
    val shape = if (me) RoundedCornerShape(20.dp, 6.dp, 20.dp, 20.dp) else RoundedCornerShape(6.dp, 20.dp, 20.dp, 20.dp)
    Box(modifier.clip(shape).background(if (me) C.Accent else C.Card).then(if (me) Modifier else Modifier.border(1.dp, C.Line, shape)).padding(horizontal = 14.dp, vertical = 10.dp)) {
        Text(text, style = style.copy(color = if (me) Color.White else C.Ink))
    }
}

@Composable
fun Empty(text: String, sub: String = "") {
    Column(Modifier.fillMaxWidth().padding(vertical = 18.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Bird(56.dp)
        Text(text, style = T.BodyM.copy(color = C.Sub))
        if (sub.isNotEmpty()) Text(sub, style = T.Tiny)
    }
}


// ---------- / 를 치면 뜨는 명령 목록 ----------
private const val CHO = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ"
private fun cho(s: String): String = buildString { for (ch in s) { val c = ch.code; if (c in 0xAC00..0xD7A3) append(CHO[(c - 0xAC00) / 588]) else if (ch != ' ') append(ch) } }
fun slashFilter(all: List<com.adeccokorea.omoki.assistant.Assistant.SlashItem>, q: String): List<com.adeccokorea.omoki.assistant.Assistant.SlashItem> {
    val nq = q.lowercase().replace(" ", ""); if (nq.isEmpty()) return all
    val jamo = nq.all { it in 'ㄱ'..'ㅎ' }
    return all.filter { (it.t + it.s + it.d + it.g).lowercase().replace(" ", "").contains(nq) || (jamo && cho(it.t).contains(nq)) }
}
fun slashOpen(input: String) = input.startsWith("/") && !input.contains(' ')

@Composable
fun SlashMenu(items: List<com.adeccokorea.omoki.assistant.Assistant.SlashItem>, q: String, modifier: Modifier = Modifier, onPick: (com.adeccokorea.omoki.assistant.Assistant.SlashItem) -> Unit) {
    Box(modifier.fillMaxWidth().shadow(14.dp, RoundedCornerShape(20.dp), clip = false).clip(RoundedCornerShape(20.dp)).background(C.Card).border(1.dp, C.Line, RoundedCornerShape(20.dp))) {
        androidx.compose.foundation.lazy.LazyColumn(Modifier.fillMaxWidth().heightIn(max = 300.dp), contentPadding = PaddingValues(6.dp)) {
            var last = ""
            items.forEachIndexed { i, it ->
                if (it.g != last) { val g = it.g; item(key = "h$i") { Text(g, style = T.Tiny.copy(color = C.Faint, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold), modifier = Modifier.padding(start = 12.dp, top = 10.dp, bottom = 3.dp)) }; last = it.g }
                item(key = "i$i") {
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(if (i == 0) C.AccentSoft else Color.Transparent).press { onPick(it) }.padding(horizontal = 12.dp, vertical = 11.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Text(it.t, style = T.BodyM.copy(color = if (i == 0) C.Accent else C.Ink), maxLines = 1)
                        Spacer(Modifier.width(8.dp))
                        Text(it.d.ifEmpty { it.s }, style = T.Tiny.copy(color = C.Sub), maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        if (it.s.endsWith(" ")) Text("이어서 적기", style = T.Tiny.copy(color = C.Faint))
                    }
                }
            }
        }
    }
}
