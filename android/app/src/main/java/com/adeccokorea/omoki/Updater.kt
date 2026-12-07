package com.adeccokorea.omoki

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.adeccokorea.omoki.data.Api
import com.adeccokorea.omoki.data.Store
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Request
import java.io.File

/** GitHub 릴리스 'android' 에서 새 버전 받기 */
object Updater {
    private const val BASE = "https://github.com/adcseojun-oss/omoki/releases/download/android/"
    private const val DICT = "https://raw.githubusercontent.com/adcseojun-oss/omoki/main/android/app/src/main/assets/assistant.json"

    private suspend fun get(url: String): String? = withContext(Dispatchers.IO) {
        try { Api.plain.newCall(Request.Builder().url(url).build()).execute().use { r -> if (r.isSuccessful) r.body?.string() else null } } catch (e: Exception) { null }
    }

    /** 새 버전이 있으면 받아서 설치 화면을 띄워요 */
    suspend fun check(ctx: Context, manual: Boolean = false): String {
        val txt = get(BASE + "version.txt")?.trim() ?: return if (manual) "업데이트 정보를 가져오지 못했어요." else ""
        val parts = txt.split(Regex("\\s+"))
        val code = parts.getOrNull(0)?.toIntOrNull() ?: return ""
        val name = parts.getOrNull(1) ?: ""
        if (code <= BuildConfig.VERSION_CODE) return if (manual) "최신 버전이에요 (${BuildConfig.VERSION_NAME})" else ""
        if (!manual && Store.pref("skipVer") == code.toString()) return ""
        if (Build.VERSION.SDK_INT >= 26 && !ctx.packageManager.canRequestPackageInstalls()) {
            try { ctx.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + ctx.packageName)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } catch (_: Exception) { }
            return "새 버전 $name 이 있어요. '이 출처 허용'을 켠 뒤 다시 눌러 주세요."
        }
        val f = withContext(Dispatchers.IO) {
            try {
                val dir = File(ctx.cacheDir, "updates").apply { mkdirs() }
                val out = File(dir, "Omoki.apk")
                Api.plain.newCall(Request.Builder().url(BASE + "Omoki.apk").build()).execute().use { r ->
                    if (!r.isSuccessful) return@withContext null
                    r.body?.byteStream()?.use { inp -> out.outputStream().use { inp.copyTo(it) } }
                }
                out
            } catch (e: Exception) { null }
        } ?: return "새 버전을 받지 못했어요. 잠시 뒤 다시 해 주세요."
        val uri = FileProvider.getUriForFile(ctx, ctx.packageName + ".files", f)
        ctx.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK))
        return "새 버전 $name 설치 화면을 열었어요."
    }

    suspend fun refreshDict(ctx: Context): String {
        val t = get(DICT) ?: return "받지 못했어요. 인터넷을 확인해 주세요."
        if (!t.contains("\"intents\"")) return "받은 내용이 이상해요."
        withContext(Dispatchers.IO) { File(ctx.filesDir, "assistant.json").writeText(t) }
        return "새 말 사전을 받았어요. 앱을 다시 열면 적용돼요."
    }
}
