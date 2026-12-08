package com.adeccokorea.omoki.data

import android.content.Context
import android.webkit.CookieManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.security.SecureRandom
import java.util.concurrent.TimeUnit

/** 오목이 연동 서버(Apps Script) 부르기. 로그인은 앱 안 웹 화면의 구글 쿠키를 같이 써요. */
object Api {
    private lateinit var app: Context
    fun init(ctx: Context) { app = ctx.applicationContext }

    const val UA = "Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"

    private object WebCookies : CookieJar {
        override fun loadForRequest(url: HttpUrl): List<Cookie> {
            val raw = try { CookieManager.getInstance().getCookie(url.toString()) } catch (e: Exception) { null } ?: return emptyList()
            return raw.split(";").mapNotNull { part ->
                val i = part.indexOf('='); if (i <= 0) return@mapNotNull null
                try { Cookie.Builder().name(part.substring(0, i).trim()).value(part.substring(i + 1).trim()).domain(url.host).path("/").secure().build() } catch (e: Exception) { null }
            }
        }
        override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
            val cm = try { CookieManager.getInstance() } catch (e: Exception) { return }
            cookies.forEach { cm.setCookie(url.toString(), it.toString()) }
        }
    }

    private val http: OkHttpClient by lazy {
        OkHttpClient.Builder().cookieJar(WebCookies).followRedirects(true).followSslRedirects(true)
            .connectTimeout(20, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS).callTimeout(90, TimeUnit.SECONDS)
            .addInterceptor { ch -> ch.proceed(ch.request().newBuilder().header("User-Agent", UA).build()) }
            .build()
    }
    val plain: OkHttpClient by lazy { OkHttpClient.Builder().connectTimeout(15, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS).build() }

    fun gasUrl(): String {
        val p = Store.pref("gasUrl"); if (p.startsWith("https://script.google.com/")) return p
        return try { app.assets.open("webapp_url.txt").bufferedReader().readText().trim() } catch (e: Exception) { "" }
    }
    fun token(): String = Store.pref("token")
    fun newToken(): String {
        val b = ByteArray(32); SecureRandom().nextBytes(b)
        val t = b.joinToString("") { "%02x".format(it) }
        Store.setPref("token", t); return t
    }
    fun loginUrl(id: String, token: String): String {
        val b = gasUrl(); val sep = if (b.contains("?")) "&" else "?"
        return b + sep + "page=login&os=android&id=" + java.net.URLEncoder.encode(id, "UTF-8") + "&token=" + token
    }

    data class Res(val ok: Boolean, val code: String = "", val error: String = "", val data: JSONObject = JSONObject())

    /** POST { token, action, ... } */
    suspend fun call(action: String, extra: JSONObject = JSONObject()): Res = withContext(Dispatchers.IO) {
        val url = gasUrl()
        if (url.isBlank()) return@withContext Res(false, "nourl", "연결 주소가 없어요.")
        val tk = token()
        if (tk.isBlank()) return@withContext Res(false, "relogin", "로그인이 필요해요.")
        val body = JSONObject(extra.toString()).put("token", tk).put("action", action)
        try {
            val req = Request.Builder().url(url).post(body.toString().toRequestBody("text/plain; charset=utf-8".toMediaType())).build()
            http.newCall(req).execute().use { r ->
                val host = r.request.url.host
                val text = r.body?.string() ?: ""
                if (host.startsWith("accounts.google.com") || text.trimStart().startsWith("<")) {
                    return@withContext Res(false, "login", "구글 로그인이 풀렸어요. 설정에서 다시 로그인해 주세요.")
                }
                val i1 = text.indexOf('{'); val i2 = text.lastIndexOf('}')
                if (i1 < 0 || i2 <= i1) return@withContext Res(false, "bad", "서버 응답이 이상해요. (${r.code})")
                val o = JSONObject(text.substring(i1, i2 + 1))
                if (o.optBoolean("ok")) Res(true, data = o) else Res(false, o.optString("code"), o.optString("error", "연결에 실패했어요."))
            }
        } catch (e: Exception) {
            Res(false, "net", "인터넷 연결을 확인해 주세요.")
        }
    }

    /** 다른 웹앱(직원 출근부 등) GET → JSON. 회사 구글 로그인 쿠키를 같이 써요 */
    suspend fun getJson(url: String): Res = withContext(Dispatchers.IO) {
        try {
            http.newCall(Request.Builder().url(url).get().build()).execute().use { r ->
                val host = r.request.url.host
                val text = r.body?.string() ?: ""
                if (host.startsWith("accounts.google.com") || text.trimStart().startsWith("<")) return@withContext Res(false, "login", "구글 로그인이 풀렸어요. 설정에서 다시 로그인해 주세요.")
                val i1 = text.indexOf('{'); val i2 = text.lastIndexOf('}')
                if (i1 < 0 || i2 <= i1) return@withContext Res(false, "bad", "응답이 이상해요. (${r.code})")
                val o = JSONObject(text.substring(i1, i2 + 1))
                if (o.optBoolean("ok")) Res(true, data = o) else Res(false, o.optString("code"), o.optString("error", "연결에 실패했어요."))
            }
        } catch (e: Exception) { Res(false, "net", "인터넷 연결을 확인해 주세요.") }
    }

    /** 환율 (USD 기준) */
    suspend fun fetchRates(): Map<String, Double>? = withContext(Dispatchers.IO) {
        try {
            plain.newCall(Request.Builder().url("https://open.er-api.com/v6/latest/USD").build()).execute().use { r ->
                val o = JSONObject(r.body?.string() ?: return@use null).optJSONObject("rates") ?: return@use null
                listOf("USD", "KRW", "JPY", "EUR", "CNY", "GBP").associateWith { o.optDouble(it, Double.NaN) }.filterValues { !it.isNaN() }
            }
        } catch (e: Exception) { null }
    }

    /** 날씨 (open-meteo, 키 없이) */
    suspend fun fetchWeather(lat: Double, lon: Double): JSONObject? = withContext(Dispatchers.IO) {
        try {
            val u = "https://api.open-meteo.com/v1/forecast?latitude=$lat&longitude=$lon&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min,precipitation_probability_max,weather_code&timezone=auto&forecast_days=2"
            plain.newCall(Request.Builder().url(u).build()).execute().use { r -> JSONObject(r.body?.string() ?: return@use null) }
        } catch (e: Exception) { null }
    }
}
