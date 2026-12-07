package com.adeccokorea.omoki.data

import java.text.DecimalFormat
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.abs
import kotlin.math.round

/** 날짜·시간 도우미와 한국어 날짜 알아듣기 (PC 오목이 core.js 와 같은 규칙) */
object Kt {
    val WK = listOf("일", "월", "화", "수", "목", "금", "토")
    private val WI = mapOf("일" to 0, "월" to 1, "화" to 2, "수" to 3, "목" to 4, "금" to 5, "토" to 6)
    val zone: ZoneId get() = ZoneId.systemDefault()

    fun now(): Long = System.currentTimeMillis()
    fun ldt(ms: Long): LocalDateTime = LocalDateTime.ofInstant(Instant.ofEpochMilli(ms), zone)
    fun ld(ms: Long): LocalDate = ldt(ms).toLocalDate()
    fun ms(d: LocalDate): Long = d.atStartOfDay(zone).toInstant().toEpochMilli()
    fun ms(d: LocalDateTime): Long = d.atZone(zone).toInstant().toEpochMilli()
    fun today(): LocalDate = LocalDate.now(zone)
    fun dow(d: LocalDate): Int = d.dayOfWeek.value % 7   // 일=0
    fun parseYmd(s: String?): Long? = try { if (s.isNullOrBlank()) null else ms(LocalDate.parse(s)) } catch (e: Exception) { null }
    fun dayDiff(a: Long, b: Long): Long = ChronoUnit.DAYS.between(ld(b), ld(a))
    fun hm(ms: Long): String { val t = ldt(ms); return "%02d:%02d".format(t.hour, t.minute) }
    fun hmKo(ms: Long): String { val t = ldt(ms); val h = t.hour; return (if (h < 12) "오전 " else "오후 ") + (if (h % 12 == 0) 12 else h % 12) + "시" + (if (t.minute > 0) " ${t.minute}분" else "") }
    fun dateKo(d: LocalDate): String = "${d.year}년 ${d.monthValue}월 ${d.dayOfMonth}일 (${WK[dow(d)]})"
    fun mdw(ms: Long): String { val d = ld(ms); return "${d.monthValue}월 ${d.dayOfMonth}일 ${WK[dow(d)]}요일" }

    fun formatWhen(due: Long?, hasTime: Boolean): String {
        if (due == null) return ""
        val dd = dayDiff(due, now())
        val d = ld(due)
        val day = when (dd) { 0L -> "오늘"; 1L -> "내일"; 2L -> "모레"; -1L -> "어제"; else -> "${d.monthValue}/${d.dayOfMonth}(${WK[dow(d)]})" }
        return if (hasTime) "$day ${hm(due)}" else day
    }

    fun formatRep(rep: String): String {
        if (rep.isBlank()) return ""
        if (rep == "daily") return "매일"
        if (rep == "weekdays") return "평일마다"
        Regex("^weekly:(\\d)$").find(rep)?.let { return "매주 ${WK[it.groupValues[1].toInt()]}요일" }
        if (rep == "monthly:L") return "매월 말일"
        Regex("^monthly:(\\d+)$").find(rep)?.let { return "매월 ${it.groupValues[1]}일" }
        return ""
    }

    fun testRepDay(rep: String, d: LocalDate): Boolean {
        if (rep == "daily") return true
        if (rep == "weekdays") return dow(d) in 1..5
        Regex("^weekly:(\\d)$").find(rep)?.let { return dow(d) == it.groupValues[1].toInt() }
        if (rep == "monthly:L") return d.dayOfMonth == d.lengthOfMonth()
        Regex("^monthly:(\\d+)$").find(rep)?.let { return d.dayOfMonth == minOf(it.groupValues[1].toInt(), d.lengthOfMonth()) }
        return false
    }
    fun nextRepDate(rep: String, from: LocalDate): LocalDate {
        var d = from
        repeat(400) { if (testRepDay(rep, d)) return d; d = d.plusDays(1) }
        return from
    }

    // ---------- 할 일 묶음 ----------
    val GroupOrder = listOf("밀린 일", "오늘", "내일", "이번 주", "나중에", "날짜 없음", "완료")
    fun group(t: Todo): String {
        if (t.done) return "완료"
        val due = t.due ?: return "날짜 없음"
        val today = today(); val d = ld(due)
        if (d.isBefore(today)) return "밀린 일"
        if (d == today) return "오늘"
        if (d == today.plusDays(1)) return "내일"
        val toSun = if (dow(today) == 0) 0 else 7 - dow(today)
        if (!d.isAfter(today.plusDays(toSun.toLong()))) return "이번 주"
        return "나중에"
    }

    // ---------- 날짜 알아듣기 ----------
    data class When(val due: Long?, val hasTime: Boolean, val title: String)
    private fun cut(t: String, idx: Int, len: Int) = t.substring(0, idx) + " " + t.substring(idx + len)
    private fun cleanTitle(t: String, orig: String): String {
        val c = t.replace(Regex("(^|\\s)(에|에는|까지|부터|쯤|경|중에|안에)(?=\\s|$)"), " ").replace(Regex("\\s+"), " ").trim()
        return c.ifEmpty { orig.trim() }
    }

    fun parseWhen(text: String): When {
        val nowMs = now(); val nowT = ldt(nowMs); val today = nowT.toLocalDate()
        var t = " $text "
        var date: LocalDate? = null
        var hour: Int? = null; var min = 0; var mer = ""
        Regex("(\\d+)\\s*(분|시간)\\s*(후|뒤|있다가)").find(t)?.let { m ->
            val n = m.groupValues[1].toLong()
            val due = if (m.groupValues[2] == "분") nowT.plusMinutes(n) else nowT.plusHours(n)
            t = cut(t, m.range.first, m.value.length)
            return When(ms(due.withSecond(0).withNano(0)), true, cleanTitle(t, text))
        }
        Regex("(\\d+)\\s*일\\s*(후|뒤)").find(t)?.let { m -> date = today.plusDays(m.groupValues[1].toLong()); t = cut(t, m.range.first, m.value.length) }
        if (date == null) {
            var mo = 0; var dd = 0; var idx = -1; var len = 0
            val m1 = Regex("(\\d{1,2})\\s*월\\s*(\\d{1,2})\\s*일").find(t)
            if (m1 != null) { mo = m1.groupValues[1].toInt(); dd = m1.groupValues[2].toInt(); idx = m1.range.first; len = m1.value.length }
            else Regex("(^|[^\\d/])(\\d{1,2})/(\\d{1,2})(?![\\d/])").find(t)?.let { m ->
                mo = m.groupValues[2].toInt(); dd = m.groupValues[3].toInt(); idx = m.range.first + m.groupValues[1].length; len = m.value.length - m.groupValues[1].length
            }
            if (idx >= 0 && mo in 1..12 && dd >= 1 && dd <= LocalDate.of(today.year, mo, 1).lengthOfMonth()) {
                var d = LocalDate.of(today.year, mo, dd)
                if (d.isBefore(today)) d = d.plusYears(1)
                date = d; t = cut(t, idx, len)
            }
        }
        if (date == null) Regex("(다음\\s*주|담주)\\s*([월화수목금토일])(요일)?").find(t)?.let { m ->
            val dw = dow(today); val monOff = if (dw == 0) -6 else 1 - dw
            val nextMon = today.plusDays((monOff + 7).toLong()); val wi = WI[m.groupValues[2]]!!
            date = nextMon.plusDays((if (wi == 0) 6 else wi - 1).toLong()); t = cut(t, m.range.first, m.value.length)
        }
        if (date == null) Regex("(이번\\s*주\\s*)?([월화수목금토일])요일").find(t)?.let { m ->
            val diff = (WI[m.groupValues[2]]!! - dow(today) + 7) % 7
            date = today.plusDays(diff.toLong()); t = cut(t, m.range.first, m.value.length)
        }
        if (date == null) {
            val words = listOf(Regex("내일\\s*모레") to 2, Regex("오늘") to 0, Regex("내일") to 1, Regex("모레") to 2, Regex("글피") to 3, Regex("주말") to -1)
            for ((rx, n) in words) {
                val m = rx.find(t) ?: continue
                date = if (n < 0) today.plusDays(((6 - dow(today) + 7) % 7).toLong()) else today.plusDays(n.toLong())
                t = cut(t, m.range.first, m.value.length); break
            }
        }
        if (date == null) Regex("(^|[^\\d월/])(\\d{1,2})\\s*일(?!\\s*(후|뒤|간|동안|째))").find(t)?.let { m ->
            val d2 = m.groupValues[2].toInt()
            if (d2 in 1..31) {
                var ym = today.withDayOfMonth(1)
                if (d2 < today.dayOfMonth) ym = ym.plusMonths(1)
                if (d2 <= ym.lengthOfMonth()) { date = ym.withDayOfMonth(d2); t = cut(t, m.range.first + m.groupValues[1].length, m.value.length - m.groupValues[1].length) }
            }
        }
        val mt = Regex("(오전|오후|아침|낮|저녁|밤|새벽)?\\s*(\\d{1,2})\\s*:\\s*(\\d{2})").find(t)
        if (mt != null) { mer = mt.groupValues[1]; hour = mt.groupValues[2].toInt(); min = mt.groupValues[3].toInt(); t = cut(t, mt.range.first, mt.value.length) }
        else {
            val m2 = Regex("(오전|오후|아침|낮|저녁|밤|새벽)?\\s*(\\d{1,2})\\s*시(?!간)\\s*(반|(\\d{1,2})\\s*분)?").find(t)
            if (m2 != null) {
                mer = m2.groupValues[1]; hour = m2.groupValues[2].toInt()
                if (m2.groupValues[3] == "반") min = 30 else if (m2.groupValues[4].isNotEmpty()) min = m2.groupValues[4].toInt()
                t = cut(t, m2.range.first, m2.value.length)
            } else Regex("정오").find(t)?.let { m -> hour = 12; min = 0; mer = "낮"; t = cut(t, m.range.first, m.value.length) }
        }
        var h = hour
        if (h != null) {
            when {
                mer in listOf("오후", "저녁", "밤") -> if (h < 12) h += 12
                mer == "낮" -> if (h <= 6) h += 12
                mer in listOf("오전", "아침", "새벽") -> if (h == 12) h = 0
                h in 1..7 -> h += 12
            }
            if (h > 23 || min > 59) h = null
        }
        var due: Long? = null; var hasTime = false
        val dt = date
        if (h != null) {
            due = if (dt == null) {
                var x = today.atTime(h, min); if (ms(x) < nowMs) x = x.plusDays(1); ms(x)
            } else ms(dt.atTime(h, min))
            hasTime = true
        } else if (dt != null) due = ms(dt)
        return When(due, hasTime, cleanTitle(t, text))
    }

    data class Extra(val pri: Boolean, val rep: String, val remind: Boolean, val rest: String)
    fun parseExtra(text: String): Extra {
        var t = " $text "; var pri = false; var rep = ""; var remind = false
        val mp = Regex("(\\s)(!{1,3}|중요|긴급|급함)(?=[\\s:：])").find(t)
        if (mp != null) { pri = true; t = cut(t, mp.range.first + 1, mp.value.length - 1) }
        else if (Regex("!+\\s*$").containsMatchIn(t)) { pri = true; t = t.replace(Regex("!+\\s*$"), " ") }
        Regex("\\s*(이?라고|하라고|하고|좀)?\\s*(알려\\s*줘요?|알려\\s*주세요|알려\\s*줄래|알림\\s*줘|리마인드(\\s*해?\\s*줘)?|깨워\\s*줘)[\\s.!~]*$").find(t)?.let { m ->
            remind = true; t = t.substring(0, m.range.first) + (if (m.groupValues[1] == "라고") "기" else "") + " "
        }
        Regex("(매\\s*평일|평일\\s*마다|평일\\s*매일|주중\\s*매일)").find(t)?.let { m -> rep = "weekdays"; t = cut(t, m.range.first, m.value.length) }
        if (rep.isEmpty()) Regex("(매\\s*일|날마다)").find(t)?.let { m -> rep = "daily"; t = cut(t, m.range.first, m.value.length) }
        if (rep.isEmpty()) (Regex("매\\s*주\\s*([월화수목금토일])\\s*(요일)?").find(t) ?: Regex("([월화수목금토일])\\s*요일\\s*마다").find(t))?.let { m ->
            rep = "weekly:" + WI[m.groupValues[1]]; t = cut(t, m.range.first, m.value.length)
        }
        if (rep.isEmpty()) Regex("매\\s*주").find(t)?.let { m -> rep = "weekly:" + dow(today()); t = cut(t, m.range.first, m.value.length) }
        if (rep.isEmpty()) {
            val ml = Regex("매\\s*(달|월)\\s*(말일?|마지막\\s*날)").find(t)
            if (ml != null) { rep = "monthly:L"; t = cut(t, ml.range.first, ml.value.length) }
            else {
                val md = Regex("매\\s*(달|월)\\s*(\\d{1,2})\\s*일").find(t)
                if (md != null && md.groupValues[2].toInt() in 1..31) { rep = "monthly:" + md.groupValues[2].toInt(); t = cut(t, md.range.first, md.value.length) }
                else Regex("매\\s*(달|월)").find(t)?.let { m -> rep = "monthly:" + today().dayOfMonth; t = cut(t, m.range.first, m.value.length) }
            }
        }
        return Extra(pri, rep, remind, t.replace(Regex("\\s+"), " ").trim())
    }

    data class ParsedTodo(val title: String, val due: Long?, val hasTime: Boolean, val pri: Boolean, val rep: String, val remind: Boolean)
    fun parseTodo(text: String): ParsedTodo {
        val x = parseExtra(text); val p = parseWhen(x.rest)
        var due = p.due; val hasTime = p.hasTime; var title = p.title
        if (p.due != null && title == x.rest.trim()) title = ""
        if (x.rep.isNotEmpty()) {
            val nowMs = now(); val d0 = nextRepDate(x.rep, today())
            if (hasTime && p.due != null) {
                val tm = ldt(p.due)
                var dd = ms(d0.atTime(tm.hour, tm.minute))
                if (dd <= nowMs) dd = ms(nextRepDate(x.rep, today().plusDays(1)).atTime(tm.hour, tm.minute))
                due = dd
            } else due = ms(d0)
        }
        if (title.isEmpty()) title = if (x.remind) "알림" else x.rest
        if (title.isEmpty()) title = "할 일"
        return ParsedTodo(title, due, hasTime, x.pri, x.rep, x.remind && hasTime)
    }
    fun todoPreview(text: String): String {
        val p = parseTodo(text); val parts = ArrayList<String>(); val w = formatWhen(p.due, p.hasTime)
        if (p.remind) parts.add("알림 $w") else if (w.isNotEmpty()) parts.add(w)
        if (p.rep.isNotEmpty()) parts.add(formatRep(p.rep))
        if (p.pri) parts.add("중요")
        parts.add(p.title)
        return parts.joinToString(" · ")
    }
    private val EventWords = Regex("회의|미팅|약속|면담|점심|식사|회식|방문|교육|세미나|인터뷰|면접|통화|콜|진료|병원|행사|워크숍|출장|발표|모임|예약")
    fun guessKind(text: String): String {
        if (Regex("^\\s*(메모|memo)(\\s*[:：]|\\s)").containsMatchIn(text)) return "memo"
        if (Regex("(매\\s*일|날마다|매\\s*주|매\\s*(달|월)|평일\\s*마다|매\\s*평일|요일\\s*마다|알려\\s*줘|알려\\s*주세요|리마인드)").containsMatchIn(text)) return "todo"
        val p = parseWhen(text)
        if (p.hasTime && EventWords.containsMatchIn(text)) return "event"
        if (p.due == null && text.length >= 40) return "memo"
        return "todo"
    }

    // ---------- 계산 ----------
    fun fmtNum(d: Double, maxDec: Int = 2): String {
        if (abs(d - round(d)) < 1e-9 && abs(d) < 1e15) return DecimalFormat("#,##0").format(round(d))
        val pat = "#,##0." + "#".repeat(maxDec.coerceAtLeast(1))
        return DecimalFormat(pat).format(d)
    }
    private class P(val s: String) {
        var i = 0
        fun peek(): Char? = if (i < s.length) s[i] else null
        fun num(): Double {
            val st = i; while (i < s.length && (s[i].isDigit() || s[i] == '.')) i++
            if (st == i) throw IllegalStateException()
            var v = s.substring(st, i).toDouble()
            if (peek() == '%') { i++; v /= 100 }
            return v
        }
        fun factor(): Double = when (peek()) {
            '-' -> { i++; -factor() }
            '+' -> { i++; factor() }
            '(' -> { i++; val v = expr(); if (peek() != ')') throw IllegalStateException(); i++; v }
            else -> num()
        }
        fun term(): Double { var v = factor(); while (peek() == '*' || peek() == '/') { val o = s[i++]; val r = factor(); v = if (o == '*') v * r else v / r }; return v }
        fun expr(): Double { var v = term(); while (peek() == '+' || peek() == '-') { val o = s[i++]; val r = term(); v = if (o == '+') v + r else v - r }; return v }
    }
    /** "=1200*3", "3500*12" → 결과 글자 */
    fun tryCalc(text: String): String? {
        var e = text.trim(); val forced = e.startsWith("=")
        if (forced) e = e.substring(1)
        e = e.replace(Regex("[×xX]"), "*").replace("÷", "/").replace(",", "").replace(Regex("\\s"), "")
            .replace(Regex("(은|는|이|가)?(얼마|몇|계산해?줘?|계산|=|\\?)+$"), "")
        if (e.isEmpty() || !Regex("^[\\d.+\\-*/()%]+$").matches(e)) return null
        if (!Regex("\\d[+\\-*/%]|\\)").containsMatchIn(e)) return null
        if (!forced && !Regex("[*+%(]").containsMatchIn(e)) {
            val big = Regex("\\d+(\\.\\d+)?").findAll(e).any { it.value.contains('.') || it.value.toDouble() >= 100 }
            if (!big) return null
        }
        val v = try { val p = P(e); val r = p.expr(); if (p.i != e.length) return null; r } catch (x: Exception) { return null }
        if (v.isNaN() || v.isInfinite()) return null
        return fmtNum(v, 6)
    }

    private val UnitAlias = mapOf("km" to "km", "킬로미터" to "km", "m" to "m", "미터" to "m", "cm" to "cm", "센치" to "cm", "센티" to "cm", "센티미터" to "cm", "mm" to "mm", "밀리미터" to "mm",
        "mi" to "mi", "mile" to "mi", "miles" to "mi", "마일" to "mi", "in" to "in", "inch" to "in", "inches" to "in", "인치" to "in", "ft" to "ft", "feet" to "ft", "foot" to "ft", "피트" to "ft", "yd" to "yd", "야드" to "yd",
        "kg" to "kg", "킬로그램" to "kg", "키로" to "kg", "g" to "g", "그램" to "g", "lb" to "lb", "lbs" to "lb", "파운드" to "lb", "oz" to "oz", "온스" to "oz", "근" to "geun",
        "평" to "pyeong", "㎡" to "m2", "m2" to "m2", "m²" to "m2", "제곱미터" to "m2", "헤베" to "m2", "l" to "l", "리터" to "l", "ml" to "ml", "밀리리터" to "ml", "gal" to "gal", "갤런" to "gal",
        "℃" to "c", "°c" to "c", "c" to "c", "섭씨" to "c", "도" to "c", "℉" to "f", "°f" to "f", "f" to "f", "화씨" to "f", "kb" to "kb", "mb" to "mb", "gb" to "gb", "tb" to "tb", "기가" to "gb", "메가" to "mb", "테라" to "tb")
    private val UnitDef = mapOf("km" to ("len" to 1000.0), "m" to ("len" to 1.0), "cm" to ("len" to 0.01), "mm" to ("len" to 0.001), "mi" to ("len" to 1609.344), "in" to ("len" to 0.0254), "ft" to ("len" to 0.3048), "yd" to ("len" to 0.9144),
        "kg" to ("w" to 1.0), "g" to ("w" to 0.001), "lb" to ("w" to 0.45359237), "oz" to ("w" to 0.028349523125), "geun" to ("w" to 0.6), "pyeong" to ("a" to 3.305785), "m2" to ("a" to 1.0),
        "l" to ("v" to 1.0), "ml" to ("v" to 0.001), "gal" to ("v" to 3.785411784), "c" to ("t" to 0.0), "f" to ("t" to 0.0), "kb" to ("d" to 1024.0), "mb" to ("d" to 1048576.0), "gb" to ("d" to 1073741824.0), "tb" to ("d" to 1099511627776.0))
    private val UnitTo = mapOf("km" to "mi", "mi" to "km", "m" to "ft", "ft" to "m", "cm" to "in", "in" to "cm", "mm" to "in", "yd" to "m", "kg" to "lb", "lb" to "kg", "g" to "oz", "oz" to "g", "geun" to "kg", "pyeong" to "m2", "m2" to "pyeong",
        "l" to "gal", "gal" to "l", "ml" to "l", "c" to "f", "f" to "c", "kb" to "mb", "mb" to "gb", "gb" to "mb", "tb" to "gb")
    private val UnitName = mapOf("km" to "km", "m" to "m", "cm" to "cm", "mm" to "mm", "mi" to "마일", "in" to "인치", "ft" to "피트", "yd" to "야드", "kg" to "kg", "g" to "g", "lb" to "파운드", "oz" to "온스", "geun" to "근", "pyeong" to "평", "m2" to "㎡",
        "l" to "L", "ml" to "mL", "gal" to "갤런", "c" to "°C", "f" to "°F", "kb" to "KB", "mb" to "MB", "gb" to "GB", "tb" to "TB")
    private val CurAlias = mapOf("달러" to "USD", "달라" to "USD", "불" to "USD", "usd" to "USD", "$" to "USD", "엔" to "JPY", "엔화" to "JPY", "jpy" to "JPY", "유로" to "EUR", "eur" to "EUR", "€" to "EUR",
        "위안" to "CNY", "위안화" to "CNY", "cny" to "CNY", "파운드화" to "GBP", "gbp" to "GBP", "원" to "KRW", "원화" to "KRW", "krw" to "KRW")
    val CurName = mapOf("USD" to "달러", "JPY" to "엔", "EUR" to "유로", "CNY" to "위안", "GBP" to "파운드", "KRW" to "원")

    private fun resolveTok(tk: String): Pair<String, String>? {
        for (c in listOf(tk, tk.replace(Regex("(으로|로|은|는|을|를|에서|이면|면|이야|야|이|가|에)$"), ""))) {
            if (c.isEmpty()) continue
            CurAlias[c]?.let { return "cur" to it }
            UnitAlias[c]?.let { return "unit" to it }
        }
        return null
    }
    /** 결과: (보여줄 글, 복사할 값) 또는 환율이 필요하면 rates 로 계산 */
    fun tryConvert(text: String, rates: Map<String, Double>?): Pair<String, String>? {
        var t = text.trim().lowercase(); var pre: Pair<String, String>? = null
        if (t.startsWith("$")) { pre = "cur" to "USD"; t = t.substring(1).trim() } else if (t.startsWith("€")) { pre = "cur" to "EUR"; t = t.substring(1).trim() }
        val m = Regex("^(-?\\d[\\d,]*(?:\\.\\d+)?)\\s*(억|만|천)?\\s*(.*)$").find(t) ?: return null
        var num = m.groupValues[1].replace(",", "").toDoubleOrNull() ?: return null
        when (m.groupValues[2]) { "억" -> num *= 1e8; "만" -> num *= 1e4; "천" -> num *= 1e3 }
        val rest = m.groupValues[3].replace(Regex("(몇|얼마|변환|환산|계산|\\?|→|->|=|\\bto\\b|\\bin\\b|정도|쯤|이야|야|해줘|해 줘|알려줘)"), " ")
        val units = ArrayList<Pair<String, String>>(); pre?.let { units.add(it) }
        for (tk in rest.split(Regex("[\\s,]+"))) { if (tk.isEmpty()) continue; units.add(resolveTok(tk) ?: return null) }
        if (units.size !in 1..2) return null
        val from = units[0]
        if (from.first == "cur") {
            val fc = from.second
            val tc = if (units.size == 2) { if (units[1].first != "cur") return null; units[1].second } else if (fc == "KRW") "USD" else "KRW"
            if (fc == tc) return null
            if (rates == null || rates[fc] == null || rates[tc] == null) return "환율 정보를 받아오는 중이에요. 잠시 뒤 다시 물어봐 주세요." to ""
            val res = num / rates[fc]!! * rates[tc]!!
            val s = if (tc == "KRW" || tc == "JPY") DecimalFormat("#,##0").format(res) else DecimalFormat("#,##0.00").format(res)
            return "${fmtNum(num)}${CurName[fc]} = $s${CurName[tc]}" to s.replace(",", "")
        }
        val fu = from.second
        val tu = if (units.size == 2) { if (units[1].first != "unit") return null; units[1].second } else UnitTo[fu] ?: return null
        if (fu == tu) return null
        val fd = UnitDef[fu]!!; val td = UnitDef[tu]!!
        if (fd.first != td.first) return null
        val r2 = if (fd.first == "t") (if (fu == "c") num * 9 / 5 + 32 else (num - 32) * 5 / 9) else num * fd.second / td.second
        val s2 = fmtNum(r2, 3)
        return "${fmtNum(num, 3)} ${UnitName[fu]} = $s2 ${UnitName[tu]}" to s2.replace(",", "")
    }

    fun tryDateCalc(text: String): String? {
        val t = text.trim(); val today = today()
        Regex("^(오늘\\s*(부터|로부터|기준)?\\s*)?(\\d{1,5})\\s*일\\s*(뒤|후|째)\\s*(는|은|가|이)?\\s*(언제|며칠|무슨\\s*요일|몇\\s*일)?\\s*(이야|야|이지|지|일까)?\\s*\\??$").find(t)?.let { m ->
            val n = m.groupValues[3].toLong(); val d = if (m.groupValues[4] == "째") today.plusDays(n - 1) else today.plusDays(n)
            return "${n}일 ${m.groupValues[4]}는 ${dateKo(d)}이에요."
        }
        Regex("^(\\d{1,5})\\s*일\\s*전\\s*(은|는)?\\s*(언제|며칠)?\\s*\\??$").find(t)?.let { m ->
            val d = today.minusDays(m.groupValues[1].toLong()); return "${m.groupValues[1]}일 전은 ${dateKo(d)}이에요."
        }
        Regex("^(d-?day|디데이)?\\s*((\\d{4})\\s*[년.\\-/]\\s*)?(\\d{1,2})\\s*(월|[./\\-])\\s*(\\d{1,2})\\s*일?\\s*(까지|은|는|이|가)?\\s*(며칠|몇\\s*일|디데이|d-?day|무슨\\s*요일|요일|남았\\S*)?\\s*\\??$", RegexOption.IGNORE_CASE).find(t)?.let { m ->
            if (m.groupValues[1].isEmpty() && m.groupValues[8].isEmpty()) return null
            val y = m.groupValues[3].toIntOrNull() ?: today.year; val mo = m.groupValues[4].toInt(); val dd = m.groupValues[6].toInt()
            if (mo !in 1..12 || dd < 1 || dd > LocalDate.of(y, mo, 1).lengthOfMonth()) return null
            var d = LocalDate.of(y, mo, dd)
            if (m.groupValues[3].isEmpty() && d.isBefore(today) && !m.groupValues[8].contains("요일")) d = d.plusYears(1)
            val diff = ChronoUnit.DAYS.between(today, d)
            val dl = if (diff == 0L) "D-Day" else if (diff > 0) "D-$diff" else "D+${-diff}"
            return "${dateKo(d)} · $dl"
        }
        return null
    }

    fun weekOfYear(d: LocalDate): Int = d.get(java.time.temporal.IsoFields.WEEK_OF_WEEK_BASED_YEAR)
    fun isWeekend(d: LocalDate) = d.dayOfWeek == DayOfWeek.SATURDAY || d.dayOfWeek == DayOfWeek.SUNDAY
}
