package com.adeccokorea.omoki

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.adeccokorea.omoki.data.Kt
import com.adeccokorea.omoki.data.Store
import com.adeccokorea.omoki.ui.AppVm
import com.adeccokorea.omoki.ui.Bird
import com.adeccokorea.omoki.ui.C
import com.adeccokorea.omoki.ui.InputBar
import com.adeccokorea.omoki.ui.OmokiTheme
import com.adeccokorea.omoki.ui.T
import com.adeccokorea.omoki.ui.press

/** 위젯의 '빠른 입력' — 앱을 열지 않고 바로 적기·묻기 */
class QuickActivity : ComponentActivity() {
    private val vm: AppVm by viewModels()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val preset = intent.getStringExtra("preset") ?: ""
        setContent {
            OmokiTheme {
                val st by Store.state.collectAsStateWithLifecycle()
                var input by remember { mutableStateOf(preset) }
                var asked by remember { mutableStateOf(false) }
                val last = st.chat.lastOrNull()
                Box(Modifier.fillMaxSize().press { finish() }, contentAlignment = Alignment.BottomCenter) {
                    Column(Modifier.fillMaxWidth().imePadding().clip(RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp)).background(C.Paper).press { }.padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Bird(40.dp, vm.mood)
                            Spacer(Modifier.width(8.dp))
                            Column(Modifier.weight(1f)) {
                                Text("오목이 빠른 입력", style = T.Title)
                                Text("할 일·메모·질문 무엇이든", style = T.Tiny)
                            }
                            Text("앱 열기", style = T.Tiny.copy(color = C.Accent), modifier = Modifier.press {
                                startActivity(android.content.Intent(this@QuickActivity, MainActivity::class.java).putExtra("tab", "chat")); finish()
                            }.padding(8.dp))
                        }
                        AnimatedVisibility(asked && (vm.thinking || (last != null && !last.me)), enter = fadeIn() + expandVertically()) {
                            Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(C.Card).padding(14.dp)) {
                                Text(if (vm.thinking) "생각하는 중…" else last?.text ?: "", style = T.Body)
                            }
                        }
                        val slashItems = if (com.adeccokorea.omoki.ui.slashOpen(input)) com.adeccokorea.omoki.ui.slashFilter(vm.ast.slashList(), input.drop(1)) else emptyList()
                        val pick: (com.adeccokorea.omoki.assistant.Assistant.SlashItem) -> Unit = { it -> if (it.s.endsWith(" ")) input = it.s else { asked = true; vm.send(it.s, this@QuickActivity); input = "" } }
                        AnimatedVisibility(slashItems.isNotEmpty(), enter = fadeIn() + expandVertically()) {
                            com.adeccokorea.omoki.ui.SlashMenu(slashItems, input.drop(1), onPick = pick)
                        }
                        InputBar(input, { input = it }, onSend = { if (slashItems.isNotEmpty()) pick(slashItems[0]) else if (input.isNotBlank()) { asked = true; vm.send(input, this@QuickActivity); input = "" } }, onMic = {
                            startActivity(android.content.Intent(this@QuickActivity, MainActivity::class.java).putExtra("mic", true)); finish()
                        }, hint = "내일 3시 회의 · / 명령 목록")
                        Text(Kt.mdw(System.currentTimeMillis()), style = T.Tiny.copy(color = C.Faint), modifier = Modifier.padding(start = 6.dp))
                    }
                }
            }
        }
    }
}
