package com.adeccokorea.omoki.data

import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.util.UUID

fun newId(): String = UUID.randomUUID().toString().replace("-", "")

fun isoOf(ms: Long?): Any = if (ms == null) JSONObject.NULL else Instant.ofEpochMilli(ms).toString()
fun msOf(v: Any?): Long? {
    if (v == null || v == JSONObject.NULL) return null
    val s = v.toString()
    if (s.isBlank() || s == "null") return null
    return try { Instant.parse(s).toEpochMilli() } catch (e: Exception) { null }
}

/** 할 일 (PC 오목이와 같은 모양) */
data class Todo(
    val id: String = newId(),
    val title: String,
    val due: Long? = null,
    val hasTime: Boolean = false,
    val done: Boolean = false,
    val doneAt: Long? = null,
    val pri: Boolean = false,
    val rep: String = "",
    val remind: Boolean = false,
    val created: Long = System.currentTimeMillis(),
    val u: Long = System.currentTimeMillis(),
    val notified: Boolean = false,
) {
    fun toServer(): JSONObject = JSONObject()
        .put("title", title).put("due", isoOf(due)).put("hasTime", hasTime).put("done", done)
        .put("doneAt", isoOf(doneAt)).put("pri", pri).put("rep", rep).put("remind", remind).put("created", isoOf(created))

    fun toLocal(): JSONObject = toServer().put("id", id).put("u", u).put("notified", notified)

    companion object {
        fun from(id: String, v: JSONObject, u: Long, notified: Boolean = false) = Todo(
            id = id, title = v.optString("title", "할 일"), due = msOf(v.opt("due")), hasTime = v.optBoolean("hasTime"),
            done = v.optBoolean("done"), doneAt = msOf(v.opt("doneAt")), pri = v.optBoolean("pri"), rep = v.optString("rep", ""),
            remind = v.optBoolean("remind"), created = msOf(v.opt("created")) ?: u, u = u, notified = notified,
        )
        fun fromLocal(o: JSONObject) = from(o.getString("id"), o, o.optLong("u"), o.optBoolean("notified"))
    }
}

data class Memo(
    val id: String = newId(),
    val text: String,
    val created: Long = System.currentTimeMillis(),
    val img: String = "",          // "" 없음 · "c:<id>" 휴대폰 사진 · "pc" PC 캡처
    val u: Long = System.currentTimeMillis(),
) {
    val photoId: String? get() = if (img.startsWith("c:")) img.substring(2) else null
    fun toServer(): JSONObject = JSONObject().put("text", text).put("created", isoOf(created)).put("img", if (img.startsWith("c:")) img else (img == "pc"))
    fun toLocal(): JSONObject = JSONObject().put("text", text).put("created", isoOf(created)).put("img", img).put("id", id).put("u", u)
    companion object {
        fun imgOf(v: Any?): String = when { v is String && v.startsWith("c:") -> v; v == true -> "pc"; v is String && v == "pc" -> "pc"; else -> "" }
        fun from(id: String, v: JSONObject, u: Long) = Memo(id, v.optString("text", ""), msOf(v.opt("created")) ?: u, imgOf(v.opt("img")), u)
        fun fromLocal(o: JSONObject) = from(o.getString("id"), o, o.optLong("u"))
    }
}

/** 메모장 (id "pad" = PC 바탕화면 메모의 메모장 칸) */
data class Note(
    val id: String = newId().take(12),
    val text: String,
    val updated: Long = System.currentTimeMillis(),
    val u: Long = System.currentTimeMillis(),
    val color: Int = 0,
) {
    val title: String get() {
        val first = text.lineSequence().map { it.trim() }.firstOrNull { it.isNotEmpty() }
        return when {
            first != null -> first.take(30)
            id == PAD_ID -> "바탕화면 메모장"
            else -> "새 메모장"
        }
    }
    val body: String get() {
        val lines = text.lines()
        val i = lines.indexOfFirst { it.isNotBlank() }
        return if (i < 0) "" else lines.drop(i + 1).joinToString("\n").trim()
    }
    fun toServer(): JSONObject = JSONObject().put("text", text).put("updated", isoOf(updated))
    fun toLocal(): JSONObject = toServer().put("id", id).put("u", u).put("color", color)
    companion object {
        const val PAD_ID = "pad"
        fun from(id: String, v: JSONObject, u: Long, color: Int = 0) = Note(id, v.optString("text", ""), msOf(v.opt("updated")) ?: u, u, color)
        fun fromLocal(o: JSONObject) = from(o.getString("id"), o, o.optLong("u"), o.optInt("color", 0))
    }
}

data class CalEvent(
    val id: String, val title: String, val start: Long, val end: Long, val allDay: Boolean, val location: String,
) {
    fun toJson(): JSONObject = JSONObject().put("id", id).put("title", title).put("start", start).put("end", end).put("allDay", allDay).put("location", location)
    companion object {
        fun fromServer(o: JSONObject): CalEvent? {
            val allDay = o.optBoolean("allDay")
            val start: Long; val end: Long
            if (allDay) {
                start = Kt.parseYmd(o.optString("date")) ?: return null
                end = Kt.parseYmd(o.optString("endDate")) ?: (start + 86_400_000L)
            } else {
                start = msOf(o.opt("start")) ?: return null
                end = msOf(o.opt("end")) ?: start
            }
            return CalEvent(o.optString("id"), o.optString("title", "(제목 없음)"), start, end, allDay, o.optString("location", ""))
        }
        fun fromJson(o: JSONObject) = CalEvent(o.getString("id"), o.optString("title"), o.optLong("start"), o.optLong("end"), o.optBoolean("allDay"), o.optString("location"))
    }
}

data class Mail(val id: String, val subject: String, val from: String, val date: Long) {
    val sender: String get() {
        val m = Regex("^\\s*\"?([^\"<]+?)\"?\\s*<").find(from)
        return (m?.groupValues?.get(1) ?: from).trim()
    }
    fun toJson(): JSONObject = JSONObject().put("id", id).put("subject", subject).put("from", from).put("date", date)
    companion object {
        fun fromServer(o: JSONObject) = Mail(o.optString("id"), o.optString("subject", "(제목 없음)"), o.optString("from"), msOf(o.opt("date")) ?: 0L)
        fun fromJson(o: JSONObject) = Mail(o.getString("id"), o.optString("subject"), o.optString("from"), o.optLong("date"))
    }
}

/** 대화 기록 */
data class ChatMsg(
    val id: String = newId(),
    val me: Boolean,
    val text: String,
    val at: Long = System.currentTimeMillis(),
    val card: JSONObject? = null,
) {
    fun toJson(): JSONObject = JSONObject().put("id", id).put("me", me).put("text", text).put("at", at).put("card", card ?: JSONObject.NULL)
    companion object {
        fun fromJson(o: JSONObject) = ChatMsg(o.getString("id"), o.optBoolean("me"), o.optString("text"), o.optLong("at"), o.optJSONObject("card"))
    }
}

data class Account(
    val id: String = "",
    val name: String = "",
    val email: String = "",
) {
    val signedIn: Boolean get() = id.isNotBlank()
}

data class AppState(
    val account: Account = Account(),
    val todos: List<Todo> = emptyList(),
    val memos: List<Memo> = emptyList(),
    val notes: List<Note> = emptyList(),
    val events: List<CalEvent> = emptyList(),
    val mails: List<Mail> = emptyList(),
    val unread: Int = 0,
    val chat: List<ChatMsg> = emptyList(),
    val rev: Long = 0,
    val lastSync: Long = 0,
    val lastCal: Long = 0,
    val syncing: Boolean = false,
    val syncError: String = "",
    val dirty: Set<String> = emptySet(),
    val focusUntil: Long = 0,
    val focusMin: Int = 25,
    val quietUntil: Long = 0,
)

internal fun <T> JSONArray?.mapObjects(f: (JSONObject) -> T?): List<T> {
    if (this == null) return emptyList()
    val out = ArrayList<T>(length())
    for (i in 0 until length()) { val o = optJSONObject(i) ?: continue; try { f(o)?.let { out.add(it) } } catch (_: Exception) { } }
    return out
}
