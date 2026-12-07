package com.adeccokorea.omoki

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognizerIntent
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.CheckCircle
import androidx.compose.material.icons.rounded.ChatBubble
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material.icons.rounded.WbSunny
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import com.adeccokorea.omoki.data.Sync
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.ui.AppVm
import com.adeccokorea.omoki.ui.C
import com.adeccokorea.omoki.ui.ChatScreen
import com.adeccokorea.omoki.ui.MicBus
import com.adeccokorea.omoki.ui.NoteEditor
import com.adeccokorea.omoki.ui.OmokiTheme
import com.adeccokorea.omoki.ui.SettingsScreen
import com.adeccokorea.omoki.ui.T
import com.adeccokorea.omoki.ui.TasksScreen
import com.adeccokorea.omoki.ui.TodayScreen
import com.adeccokorea.omoki.ui.press
import com.adeccokorea.omoki.widget.Widgets
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val vm: AppVm by viewModels()

    private val speech = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        val t = r.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        if (!t.isNullOrBlank()) { vm.send(t, this); vm.tab = "chat" }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(statusBarStyle = SystemBarStyle.light(0x00000000, 0x00000000), navigationBarStyle = SystemBarStyle.light(0x00000000, 0x00000000))
        MicBus.request = {
            val i = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ko-KR").putExtra(RecognizerIntent.EXTRA_PROMPT, "오목이에게 말해 주세요")
            try { speech.launch(i) } catch (e: Exception) { vm.toast = "이 휴대폰은 음성 입력을 쓸 수 없어요." }
        }
        handle(intent)
        if (Build.VERSION.SDK_INT >= 33 && !Store.prefBool("askedNotif", false)) {
            Store.setPref("askedNotif", true)
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
        }
        setContent { OmokiTheme { Root(vm) } }
        // 앱을 보고 있는 동안: 다른 기기(PC) 변경을 20초마다 확인 (바뀐 게 없으면 서버가 바로 답해요)
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (true) {
                    delay(20_000)
                    if (Store.s.account.signedIn && !Store.s.syncing) {
                        Sync.run(withCal = System.currentTimeMillis() - Store.s.lastCal > 3 * 60_000)
                        Widgets.updateAll(this@MainActivity)
                    }
                }
            }
        }
        lifecycleScope.launch {
            val last = Store.prefs.optLong("updAt")
            if (System.currentTimeMillis() - last > 6 * 3600_000L) { Store.setPref("updAt", System.currentTimeMillis()); val m = Updater.check(this@MainActivity); if (m.isNotEmpty()) vm.toast = m }
        }
    }

    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); handle(intent) }

    override fun onResume() {
        super.onResume()
        vm.refresh()
        Widgets.updateAllAsync(this)
    }

    private fun handle(i: Intent?) {
        i ?: return
        i.getStringExtra("tab")?.let { vm.tab = it }
        i.getStringExtra("note")?.let { vm.openNote = it }
        i.getStringExtra("ask")?.let { if (it.isNotBlank()) { vm.send(it, this); vm.tab = "chat" } }
        if (i.getBooleanExtra("mic", false)) { vm.tab = "chat"; window.decorView.post { MicBus.request?.invoke() } }
        i.getStringExtra("openUrl")?.let { vm.runEffect(com.adeccokorea.omoki.assistant.Effect.OpenUrl(it), this) }
        if (i.action == Intent.ACTION_SEND) i.getStringExtra(Intent.EXTRA_TEXT)?.let { t ->
            vm.tab = "chat"
            Store.addChat(com.adeccokorea.omoki.data.ChatMsg(me = true, text = t))
            Store.addChat(com.adeccokorea.omoki.data.ChatMsg(me = false, text = "받은 글을 어떻게 할까요?", card = org.json.JSONObject().put("type", "choice").put("options", org.json.JSONArray()
                .put(org.json.JSONObject().put("label", "💻 PC로 보내기").put("cmd", "@pc $t"))
                .put(org.json.JSONObject().put("label", "메모로 저장").put("cmd", "@memo $t"))
                .put(org.json.JSONObject().put("label", "할 일로 추가").put("cmd", "@todo $t"))
                .put(org.json.JSONObject().put("label", "메모장에 적기").put("cmd", "@note $t")))))
        }
        setIntent(Intent())
    }
}

@Composable
private fun Root(vm: AppVm) {
    val st by Store.state.collectAsStateWithLifecycle()
    Box(Modifier.fillMaxSize().background(C.Paper)) {
        Column(Modifier.fillMaxSize().imePadding()) {
            AnimatedContent(vm.tab.let { if (it == "memos") "tasks" else it }, label = "tab", modifier = Modifier.weight(1f),
                transitionSpec = { (fadeIn(tween(200)) + slideInVertically(tween(260)) { it / 24 }) togetherWith fadeOut(tween(120)) }) { tab ->
                when (tab) {
                    "chat" -> ChatScreen(st, vm)
                    "tasks" -> TasksScreen(st, vm)
                    "settings" -> SettingsScreen(st, vm)
                    else -> TodayScreen(st, vm)
                }
            }
            NavBar(vm.tab) { vm.tab = it }
        }
        AnimatedVisibility(vm.openNote != null, enter = fadeIn(tween(180)) + scaleIn(tween(220), initialScale = 0.96f), exit = fadeOut(tween(150))) {
            vm.openNote?.let { id -> NoteEditor(id, vm) { vm.openNote = null } }
        }
        val toast = vm.toast
        AnimatedVisibility(toast != null, modifier = Modifier.align(Alignment.BottomCenter).padding(bottom = 110.dp),
            enter = fadeIn() + slideInVertically { it }, exit = fadeOut() + slideOutVertically { it }) {
            Box(Modifier.padding(horizontal = 24.dp).clip(RoundedCornerShape(14.dp)).background(Color(0xEE1E2226)).padding(horizontal = 16.dp, vertical = 12.dp)) {
                Text(toast ?: "", style = T.Small.copy(color = Color.White))
            }
        }
        LaunchedEffect(toast) { if (toast != null) { delay(2800); vm.toast = null } }
    }
}

@Composable
private fun NavBar(cur: String, onPick: (String) -> Unit) {
    val items = listOf(Triple("today", "오늘", Icons.Rounded.WbSunny), Triple("chat", "대화", Icons.Rounded.ChatBubble), Triple("tasks", "할 일·메모", Icons.Rounded.CheckCircle), Triple("settings", "설정", Icons.Rounded.Settings))
    Column(Modifier.fillMaxWidth().background(Color(0xFFFBFAF7))) {
        Box(Modifier.fillMaxWidth().height(1.dp).background(C.Line))
        Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 8.dp, vertical = 6.dp)) {
            items.forEach { (k, label, icon) ->
                val on = cur == k || (k == "tasks" && cur == "memos")
                NavItem(label, icon, on, Modifier.weight(1f)) { onPick(k) }
            }
        }
    }
}

@Composable
private fun NavItem(label: String, icon: ImageVector, on: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val sc by animateFloatAsState(if (on) 1f else 0.9f, spring(dampingRatio = 0.5f), label = "s")
    Column(modifier.clip(RoundedCornerShape(14.dp)).press(onClick = onClick).padding(vertical = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.width(56.dp).height(30.dp).clip(RoundedCornerShape(15.dp)).background(if (on) C.AccentSoft else Color.Transparent), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = label, tint = if (on) C.Accent else C.Faint, modifier = Modifier.size(22.dp).graphicsLayer { scaleX = sc; scaleY = sc })
        }
        Text(label, style = T.Tiny.copy(color = if (on) C.Accent else C.Sub))
    }
}
