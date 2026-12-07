package com.adeccokorea.omoki.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * 앱 데이터 한 곳. 바꾸면 바로 파일에 저장하고, 서버로 보낼 항목은 dirty 에 표시.
 * dirty 키: "t:<id>" 할 일, "m:<id>" 메모, "n:<id>" 메모장. 지운 항목은 "-t:<id>" 처럼 앞에 '-'.
 */
object Store {
    private lateinit var file: File
    private lateinit var prefsFile: File
    private val _s = MutableStateFlow(AppState())
    val state: StateFlow<AppState> = _s.asStateFlow()
    val s: AppState get() = _s.value
    var onChanged: (() -> Unit)? = null
    var rates: Map<String, Double>? = null
    var ratesAt: Long = 0
    var prefs = JSONObject()
        private set

    fun init(ctx: Context) {
        if (::file.isInitialized) return
        Photos.init(ctx)
        file = File(ctx.filesDir, "state.json")
        prefsFile = File(ctx.filesDir, "prefs.json")
        try { if (prefsFile.exists()) prefs = JSONObject(prefsFile.readText()) } catch (_: Exception) { }
        try { if (file.exists()) _s.value = load(JSONObject(file.readText())) } catch (_: Exception) { }
        try {
            val r = prefs.optJSONObject("rates")
            if (r != null) { rates = r.keys().asSequence().associateWith { r.getDouble(it) }; ratesAt = prefs.optLong("ratesAt") }
        } catch (_: Exception) { }
    }

    // ---------- 설정 ----------
    fun pref(k: String, def: String = ""): String = prefs.optString(k, def)
    fun prefInt(k: String, def: Int): Int = prefs.optInt(k, def)
    fun prefBool(k: String, def: Boolean): Boolean = prefs.optBoolean(k, def)
    fun setPref(k: String, v: Any?) { prefs.put(k, v ?: JSONObject.NULL); savePrefs() }
    fun saveRates(r: Map<String, Double>) { rates = r; ratesAt = System.currentTimeMillis(); prefs.put("rates", JSONObject(r)); prefs.put("ratesAt", ratesAt); savePrefs() }
    private fun savePrefs() { try { prefsFile.writeText(prefs.toString()) } catch (_: Exception) { } }

    private fun load(o: JSONObject): AppState {
        val a = o.optJSONObject("account")
        return AppState(
            account = Account(a?.optString("id") ?: "", a?.optString("name") ?: "", a?.optString("email") ?: ""),
            todos = o.optJSONArray("todos").mapObjects { Todo.fromLocal(it) },
            memos = o.optJSONArray("memos").mapObjects { Memo.fromLocal(it) },
            notes = o.optJSONArray("notes").mapObjects { Note.fromLocal(it) },
            events = o.optJSONArray("events").mapObjects { CalEvent.fromJson(it) },
            mails = o.optJSONArray("mails").mapObjects { Mail.fromJson(it) },
            unread = o.optInt("unread"),
            chat = o.optJSONArray("chat").mapObjects { ChatMsg.fromJson(it) },
            rev = o.optLong("rev"), lastSync = o.optLong("lastSync"), lastCal = o.optLong("lastCal"),
            dirty = o.optJSONArray("dirty")?.let { arr -> (0 until arr.length()).map { arr.getString(it) }.toSet() } ?: emptySet(),
            focusUntil = o.optLong("focusUntil"), focusMin = o.optInt("focusMin", 25), quietUntil = o.optLong("quietUntil"),
        )
    }

    @Synchronized private fun save(st: AppState) {
        val o = JSONObject()
            .put("account", JSONObject().put("id", st.account.id).put("name", st.account.name).put("email", st.account.email))
            .put("todos", JSONArray(st.todos.map { it.toLocal() }))
            .put("memos", JSONArray(st.memos.map { it.toLocal() }))
            .put("notes", JSONArray(st.notes.map { it.toLocal() }))
            .put("events", JSONArray(st.events.map { it.toJson() }))
            .put("mails", JSONArray(st.mails.map { it.toJson() }))
            .put("unread", st.unread)
            .put("chat", JSONArray(st.chat.takeLast(300).map { it.toJson() }))
            .put("rev", st.rev).put("lastSync", st.lastSync).put("lastCal", st.lastCal)
            .put("dirty", JSONArray(st.dirty.toList()))
            .put("focusUntil", st.focusUntil).put("focusMin", st.focusMin).put("quietUntil", st.quietUntil)
        try {
            val tmp = File(file.parentFile, "state.tmp"); tmp.writeText(o.toString()); tmp.renameTo(file)
        } catch (_: Exception) { }
    }

    /** 상태 바꾸기 (저장 + 위젯/알림 갱신 알림) */
    fun edit(persist: Boolean = true, f: (AppState) -> AppState) {
        _s.update(f)
        if (persist) save(_s.value)
        onChanged?.invoke()
    }

    // ---------- 할 일 ----------
    private fun dirtyAdd(st: AppState, key: String): Set<String> = st.dirty - ("-$key") + key
    private fun dirtyDel(st: AppState, key: String): Set<String> = st.dirty - key + ("-$key")

    fun addTodo(t: Todo) = edit { st -> st.copy(todos = st.todos + t, dirty = dirtyAdd(st, "t:${t.id}")) }
    fun updateTodo(id: String, f: (Todo) -> Todo) = edit { st ->
        st.copy(todos = st.todos.map { if (it.id == id) f(it).copy(u = System.currentTimeMillis()) else it }, dirty = dirtyAdd(st, "t:$id"))
    }
    fun deleteTodo(id: String) = edit { st -> st.copy(todos = st.todos.filter { it.id != id }, dirty = dirtyDel(st, "t:$id")) }
    fun toggleTodo(id: String) {
        val t = s.todos.firstOrNull { it.id == id } ?: return
        if (!t.done && t.rep.isNotEmpty()) {
            // 반복 할 일: 끝내면 다음 날짜로 새 할 일을 만듦 (PC 오목이와 같은 방식)
            var base = Kt.ld(t.due ?: Kt.now()).plusDays(1)
            if (!base.isAfter(Kt.today())) base = Kt.today().plusDays(1)
            val next = Kt.nextRepDate(t.rep, base)
            val nd = if (t.hasTime && t.due != null) { val tm = Kt.ldt(t.due); Kt.ms(next.atTime(tm.hour, tm.minute)) } else Kt.ms(next)
            updateTodo(id) { it.copy(done = true, doneAt = System.currentTimeMillis()) }
            addTodo(Todo(title = t.title, due = nd, hasTime = t.hasTime, pri = t.pri, rep = t.rep, remind = t.remind))
            return
        }
        updateTodo(id) { it.copy(done = !it.done, doneAt = if (!it.done) System.currentTimeMillis() else null) }
    }

    // ---------- 메모 ----------
    fun addMemo(m: Memo) = edit { st -> st.copy(memos = listOf(m) + st.memos, dirty = dirtyAdd(st, "m:${m.id}")) }
    fun updateMemo(id: String, text: String) = edit { st ->
        st.copy(memos = st.memos.map { if (it.id == id) it.copy(text = text, u = System.currentTimeMillis()) else it }, dirty = dirtyAdd(st, "m:$id"))
    }
    fun deleteMemo(id: String) = edit { st -> st.copy(memos = st.memos.filter { it.id != id }, dirty = dirtyDel(st, "m:$id")) }

    // ---------- 메모장 ----------
    fun upsertNote(id: String, text: String) = edit { st ->
        val nowMs = System.currentTimeMillis()
        val ex = st.notes.firstOrNull { it.id == id }
        val list = if (ex == null) st.notes + Note(id = id, text = text, updated = nowMs, u = nowMs)
        else st.notes.map { if (it.id == id) it.copy(text = text, updated = nowMs, u = nowMs) else it }
        st.copy(notes = list, dirty = dirtyAdd(st, "n:$id"))
    }
    fun setNoteColor(id: String, color: Int) = edit { st -> st.copy(notes = st.notes.map { if (it.id == id) it.copy(color = color) else it }) }
    fun deleteNote(id: String) = edit { st -> st.copy(notes = st.notes.filter { it.id != id }, dirty = dirtyDel(st, "n:$id")) }

    // ---------- 대화 ----------
    /** 되돌리기: 예전 목록으로 바꾸고, 달라진 것만 다른 기기에 알려요 */
    fun restore(todos0: List<Todo>, memos0: List<Memo>, notes0: List<Note>) = edit { st ->
        val now = System.currentTimeMillis()
        var d = st.dirty
        fun <T> diff(old: List<T>, new: List<T>, id: (T) -> String, pre: String): Set<String> {
            val om = old.associateBy(id); val nm = new.associateBy(id); val ch = HashSet<String>()
            for ((k, v) in nm) if (om[k] != v) { d = d - "-$pre:$k" + "$pre:$k"; ch.add(k) }
            for (k in om.keys) if (k !in nm) d = d - "$pre:$k" + "-$pre:$k"
            return ch
        }
        val ct = diff(st.todos, todos0, { it.id }, "t"); val cm = diff(st.memos, memos0, { it.id }, "m"); val cn = diff(st.notes, notes0, { it.id }, "n")
        st.copy(todos = todos0.map { if (it.id in ct) it.copy(u = now) else it }, memos = memos0.map { if (it.id in cm) it.copy(u = now) else it },
            notes = notes0.map { if (it.id in cn) it.copy(u = now) else it }, dirty = d)
    }
    fun addChat(m: ChatMsg) = edit { st -> st.copy(chat = (st.chat + m).takeLast(300)) }
    fun clearChat() = edit { st -> st.copy(chat = emptyList()) }

    fun signOut() = edit { AppState() }

    // ---------- PC로 보낼 글 (보내면 지움) ----------
    @Synchronized fun queueClip(text: String) {
        val a = prefs.optJSONArray("clipOut") ?: org.json.JSONArray()
        a.put(JSONObject().put("id", newId().take(16)).put("text", text.take(5000)).put("at", System.currentTimeMillis()))
        prefs.put("clipOut", a); savePrefs()
        onChanged?.invoke()
    }
    @Synchronized fun clipOut(): List<JSONObject> = prefs.optJSONArray("clipOut").mapObjects { it }
    @Synchronized fun clipSent(ids: Set<String>) {
        val a = org.json.JSONArray(); clipOut().filter { it.optString("id") !in ids }.forEach { a.put(it) }
        prefs.put("clipOut", a); savePrefs()
    }
    /** 사진 올리기를 못 한 것 (다음 동기화 때 다시) */
    @Synchronized fun imgPending(): Set<String> = prefs.optString("imgPending").split(",").filter { it.isNotBlank() }.toSet()
    @Synchronized fun setImgPending(s: Set<String>) { prefs.put("imgPending", s.joinToString(",")); savePrefs() }
}
