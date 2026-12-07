package com.adeccokorea.omoki.data

import org.json.JSONObject

/** 날씨 (open-meteo). 도시는 설정에서 고르고, 기본은 서울 */
object Weather {
    data class W(
        val city: String, val temp: Int, val code: Int, val min: Int, val max: Int, val rain: Int,
        val tMin: Int, val tMax: Int, val tRain: Int, val tCode: Int, val at: Long,
    ) {
        val text: String get() = describe(code)
        val emoji: String get() = icon(code)
    }

    val Cities = linkedMapOf(
        "서울" to (37.5665 to 126.9780), "인천" to (37.4563 to 126.7052), "수원" to (37.2636 to 127.0286), "성남" to (37.4200 to 127.1267),
        "부산" to (35.1796 to 129.0756), "대구" to (35.8714 to 128.6014), "대전" to (36.3504 to 127.3845), "광주" to (35.1595 to 126.8526),
        "울산" to (35.5384 to 129.3114), "세종" to (36.4800 to 127.2890), "춘천" to (37.8813 to 127.7298), "청주" to (36.6424 to 127.4890),
        "전주" to (35.8242 to 127.1480), "창원" to (35.2280 to 128.6811), "제주" to (33.4996 to 126.5312),
    )

    @Volatile var cur: W? = null
    private var tried = 0L

    fun describe(c: Int): String = when (c) {
        0 -> "맑음"; 1 -> "대체로 맑음"; 2 -> "구름 조금"; 3 -> "흐림"; 45, 48 -> "안개"
        in 51..57 -> "이슬비"; in 61..67 -> "비"; in 71..77 -> "눈"; in 80..82 -> "소나기"; 85, 86 -> "눈 소나기"; in 95..99 -> "뇌우"
        else -> "알 수 없음"
    }
    fun icon(c: Int): String = when (c) {
        0, 1 -> "☀️"; 2 -> "⛅"; 3 -> "☁️"; 45, 48 -> "🌫️"; in 51..67, in 80..82 -> "🌧️"; in 71..77, 85, 86 -> "❄️"; in 95..99 -> "⛈️"; else -> "🌤️"
    }

    suspend fun refresh(force: Boolean = false): W? {
        val c = cur
        val city = Store.pref("city", "서울").let { if (Cities.containsKey(it)) it else "서울" }
        if (!force && c != null && c.city == city && System.currentTimeMillis() - c.at < 30 * 60_000) return c
        if (!force && System.currentTimeMillis() - tried < 60_000) return c
        tried = System.currentTimeMillis()
        val (lat, lon) = Cities[city]!!
        val o: JSONObject = Api.fetchWeather(lat, lon) ?: return c
        return try {
            val cu = o.getJSONObject("current"); val d = o.getJSONObject("daily")
            fun di(k: String, i: Int) = d.getJSONArray(k).optDouble(i, 0.0)
            val w = W(city, Math.round(cu.getDouble("temperature_2m")).toInt(), cu.optInt("weather_code"),
                Math.round(di("temperature_2m_min", 0)).toInt(), Math.round(di("temperature_2m_max", 0)).toInt(), di("precipitation_probability_max", 0).toInt(),
                Math.round(di("temperature_2m_min", 1)).toInt(), Math.round(di("temperature_2m_max", 1)).toInt(), di("precipitation_probability_max", 1).toInt(),
                d.getJSONArray("weather_code").optInt(1), System.currentTimeMillis())
            cur = w; w
        } catch (e: Exception) { c }
    }
}
