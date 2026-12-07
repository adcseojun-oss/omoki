package com.adeccokorea.omoki.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.util.Base64
import androidx.exifinterface.media.ExifInterface
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File

/** 사진 메모: 줄여서 휴대폰에 저장하고, 서버에 6시간 맡겨 PC가 받아 가게 해요 */
object Photos {
    private lateinit var dir: File
    fun init(ctx: Context) { if (!::dir.isInitialized) dir = File(ctx.filesDir, "photos").apply { mkdirs() } }
    fun file(id: String) = File(dir, "$id.jpg")

    /** 고른 사진 → 메모용 사진 id (못 올리면 다음 동기화 때 다시) */
    suspend fun fromUri(ctx: Context, uri: Uri): String? = withContext(Dispatchers.IO) {
        try {
            val bytes = ctx.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@withContext null
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)
            var sample = 1
            while (maxOf(opts.outWidth, opts.outHeight) / (sample * 2) >= 1280) sample *= 2
            var bmp = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return@withContext null
            val rot = try { when (ExifInterface(bytes.inputStream()).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) { 6 -> 90f; 3 -> 180f; 8 -> 270f; else -> 0f } } catch (e: Exception) { 0f }
            val scale = 1280f / maxOf(bmp.width, bmp.height)
            if (scale < 1f || rot != 0f) {
                val m = Matrix(); if (scale < 1f) m.postScale(scale, scale); if (rot != 0f) m.postRotate(rot)
                bmp = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            }
            val out = ByteArrayOutputStream(); bmp.compress(Bitmap.CompressFormat.JPEG, 78, out)
            val id = newId().take(16)
            file(id).writeBytes(out.toByteArray())
            if (!upload(id)) Store.setImgPending(Store.imgPending() + id)
            id
        } catch (e: Exception) { null }
    }

    suspend fun upload(id: String): Boolean {
        val f = file(id); if (!f.exists()) return true
        val b64 = withContext(Dispatchers.IO) { Base64.encodeToString(f.readBytes(), Base64.NO_WRAP) }
        return Api.call("imgput", JSONObject().put("id", id).put("b64", b64)).ok
    }

    /** 휴대폰에 없으면 서버에서 받아 옴 (다른 휴대폰에서 찍은 사진) */
    suspend fun ensure(id: String): File? {
        val f = file(id); if (f.exists()) return f
        val r = Api.call("imgget", JSONObject().put("id", id))
        if (!r.ok) return null
        return withContext(Dispatchers.IO) { try { f.writeBytes(Base64.decode(r.data.optString("b64"), Base64.DEFAULT)); f } catch (e: Exception) { null } }
    }
}
