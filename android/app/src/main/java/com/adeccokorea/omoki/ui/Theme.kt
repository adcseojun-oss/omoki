package com.adeccokorea.omoki.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.adeccokorea.omoki.R

/** 시안과 같은 색 */
object C {
    val Paper = Color(0xFFF6F4EF)
    val PaperDeep = Color(0xFFEAE6DE)
    val Card = Color(0xFFFFFFFF)
    val Ink = Color(0xFF1E2226)
    val Sub = Color(0xFF5F625F)
    val Faint = Color(0xFF8A8C88)
    val Line = Color(0xFFE4DFD6)
    val Line2 = Color(0xFFEFEBE4)
    val Accent = Color(0xFF2F5D8A)
    val AccentDeep = Color(0xFF1F4469)
    val AccentSoft = Color(0xFFEEF3F8)
    val Warn = Color(0xFFB4553F)
    val WarnSoft = Color(0xFFFBF2EA)
    val Star = Color(0xFFE0A526)
    val Ok = Color(0xFF3E7A5A)
    val Blush = Color(0xFFD9A39B)
    val NoteColors = listOf(Color(0xFFFFF6D6), Color(0xFFE3EEF7), Color(0xFFE6F1E8), Color(0xFFFBE8E4), Color(0xFFEFE8F7), Color(0xFFF1EEE8))
    val NoteInk = listOf(Color(0xFF7A5C12), Color(0xFF2F5D8A), Color(0xFF3E7A5A), Color(0xFF9A4A36), Color(0xFF6A4E8F), Color(0xFF5F625F))
}

val Pretendard = FontFamily(
    Font(R.font.pretendard_regular, FontWeight.Normal),
    Font(R.font.pretendard_medium, FontWeight.Medium),
    Font(R.font.pretendard_semibold, FontWeight.SemiBold),
    Font(R.font.pretendard_bold, FontWeight.Bold),
)

object T {
    val H1 = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Bold, fontSize = 26.sp, lineHeight = 34.sp, letterSpacing = (-0.4).sp, color = C.Ink)
    val H2 = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Bold, fontSize = 20.sp, lineHeight = 28.sp, letterSpacing = (-0.3).sp, color = C.Ink)
    val Title = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Bold, fontSize = 15.sp, lineHeight = 22.sp, letterSpacing = (-0.2).sp, color = C.Ink)
    val Body = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Normal, fontSize = 15.sp, lineHeight = 23.sp, letterSpacing = (-0.2).sp, color = C.Ink)
    val BodyM = Body.copy(fontWeight = FontWeight.Medium)
    val Small = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Normal, fontSize = 13.sp, lineHeight = 19.sp, letterSpacing = (-0.1).sp, color = C.Sub)
    val Tiny = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Medium, fontSize = 12.sp, lineHeight = 16.sp, color = C.Sub)
    val Num = TextStyle(fontFamily = Pretendard, fontWeight = FontWeight.Bold, fontSize = 15.sp, color = C.Accent)
}

@Composable
fun OmokiTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = C.Accent, onPrimary = Color.White, secondary = C.Warn, background = C.Paper, surface = C.Card,
            onSurface = C.Ink, onBackground = C.Ink, surfaceVariant = C.PaperDeep, outline = C.Line,
        ),
        typography = MaterialTheme.typography.copy(
            bodyLarge = T.Body, bodyMedium = T.Body, bodySmall = T.Small, titleMedium = T.Title, labelLarge = T.BodyM, labelMedium = T.Tiny,
        ),
        content = content,
    )
}
