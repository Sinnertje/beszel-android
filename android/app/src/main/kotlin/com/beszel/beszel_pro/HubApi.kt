package com.beszel.beszel_pro

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.TreeMap

/**
 * Small client for the Beszel hub, used by the extra widgets.
 * It reuses the hub address and login token that the Flutter app keeps in SharedPreferences.
 */
object HubApi {

    class HubException(message: String, val needsLogin: Boolean = false) : Exception(message)

    data class Sys(
        val id: String,
        val name: String,
        val status: String,
        val cpu: Double?,
        val mem: Double?,
        val disk: Double?,
        val temp: Double?,
        val secUpdates: Int? = null,
        val bw: Double? = null,
    )

    fun systems(context: Context): List<Sys> {
        val body = authedGet(
            context,
            "/api/collections/systems/records?perPage=100&sort=%2Bname&fields=id,name,status,info"
        )
        val items = JSONObject(body).optJSONArray("items") ?: return emptyList()
        val out = ArrayList<Sys>()
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            val info = item.optJSONObject("info")
            out.add(
                Sys(
                    id = item.optString("id"),
                    name = item.optString("name"),
                    status = item.optString("status"),
                    cpu = info?.numberOrNull("cpu"),
                    mem = info?.numberOrNull("mp"),
                    disk = info?.numberOrNull("dp"),
                    temp = info?.numberOrNull("dt"),
                    secUpdates = info?.optJSONArray("pu")?.let { if (it.length() > 1) it.optInt(1) else null },
                    bw = info?.numberOrNull("bb") ?: info?.numberOrNull("b")?.let { it * 1024.0 * 1024.0 },
                )
            )
        }
        return out
    }

    private const val CACHE_PREFS = "haven_hub_cache"

    /**
     * Like [systems], but when the hub cannot be reached the last good answer is returned
     * together with the time it was fetched (second value). Login problems are still thrown.
     */
    fun systemsCached(context: Context): Pair<List<Sys>, Long?> {
        val prefs = context.getSharedPreferences(CACHE_PREFS, Context.MODE_PRIVATE)
        try {
            val list = systems(context)
            if (list.isNotEmpty()) {
                val arr = JSONArray()
                for (x in list) {
                    val o = JSONObject()
                    o.put("id", x.id)
                    o.put("name", x.name)
                    o.put("status", x.status)
                    if (x.cpu != null) o.put("cpu", x.cpu)
                    if (x.mem != null) o.put("mem", x.mem)
                    if (x.disk != null) o.put("disk", x.disk)
                    if (x.temp != null) o.put("temp", x.temp)
                    if (x.bw != null) o.put("bw", x.bw)
                    arr.put(o)
                }
                prefs.edit()
                    .putString("systems", arr.toString())
                    .putLong("systems_time", System.currentTimeMillis())
                    .apply()
            }
            return Pair(list, null)
        } catch (e: HubException) {
            if (e.needsLogin) throw e
            val raw = prefs.getString("systems", null) ?: throw e
            val time = prefs.getLong("systems_time", 0L)
            try {
                val arr = JSONArray(raw)
                val out = ArrayList<Sys>()
                for (i in 0 until arr.length()) {
                    val o = arr.getJSONObject(i)
                    out.add(
                        Sys(
                            id = o.optString("id"),
                            name = o.optString("name"),
                            status = o.optString("status"),
                            cpu = o.numberOrNull("cpu"),
                            mem = o.numberOrNull("mem"),
                            disk = o.numberOrNull("disk"),
                            temp = o.numberOrNull("temp"),
                            bw = o.numberOrNull("bw"),
                        )
                    )
                }
                if (out.isEmpty()) throw e
                return Pair(out, time)
            } catch (_: Exception) {
                throw e
            }
        }
    }

    /** CPU history of the last hour; falls back to the last good graph when the hub is out of reach. */
    fun cpuHistoryCached(context: Context, ids: List<String>): List<Double> {
        val prefs = context.getSharedPreferences(CACHE_PREFS, Context.MODE_PRIVATE)
        val fresh = try {
            cpuHistory(context, ids)
        } catch (_: Exception) {
            emptyList()
        }
        if (fresh.size >= 2) {
            val arr = JSONArray()
            for (v in fresh) arr.put(v)
            prefs.edit().putString("cpu_history", arr.toString()).apply()
            return fresh
        }
        val raw = prefs.getString("cpu_history", null) ?: return fresh
        return try {
            val arr = JSONArray(raw)
            val out = ArrayList<Double>()
            for (i in 0 until arr.length()) out.add(arr.getDouble(i))
            out
        } catch (_: Exception) {
            fresh
        }
    }

    /** Average CPU % over the given systems for every minute of the last hour (oldest first). */
    fun cpuHistory(context: Context, ids: List<String>): List<Double> {
        val format = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US)
        format.timeZone = TimeZone.getTimeZone("UTC")
        val since = format.format(Date(System.currentTimeMillis() - 60L * 60L * 1000L))
        val sums = TreeMap<String, DoubleArray>()
        for (id in ids) {
            try {
                val filter = "(system='$id' && type='1m' && created>'$since')"
                val body = authedGet(
                    context,
                    "/api/collections/system_stats/records?perPage=100&sort=created&fields=created,stats.cpu&filter=" +
                        URLEncoder.encode(filter, "UTF-8")
                )
                val items = JSONObject(body).optJSONArray("items") ?: continue
                for (i in 0 until items.length()) {
                    val item = items.getJSONObject(i)
                    val created = item.optString("created")
                    val stats = item.optJSONObject("stats") ?: continue
                    if (created.length < 16 || !stats.has("cpu") || stats.isNull("cpu")) continue
                    val key = created.substring(0, 16)
                    val acc = sums.getOrPut(key) { DoubleArray(2) }
                    acc[0] += stats.optDouble("cpu")
                    acc[1] += 1.0
                }
            } catch (_: Exception) {
                // One system failing should not remove the whole graph.
            }
        }
        return sums.values.map { it[0] / it[1] }
    }

    private fun JSONObject.numberOrNull(key: String): Double? =
        if (has(key) && !isNull(key)) optDouble(key) else null

    fun authedGet(context: Context, path: String): String {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val baseUrl = prefs.getString("flutter.pb_url", null)?.trim()?.trimEnd('/')
        val authRaw = prefs.getString("flutter.pb_auth", null)
        if (baseUrl.isNullOrEmpty() || authRaw.isNullOrEmpty()) {
            throw HubException("Open de app en log eerst in", true)
        }
        val auth: JSONObject? = try {
            JSONObject(authRaw)
        } catch (_: Exception) {
            null
        }
        if (auth == null) throw HubException("Open de app en log eerst in", true)
        var token = auth.optString("token")
        if (token.isEmpty()) throw HubException("Open de app en log eerst in", true)

        try {
            var response = get(baseUrl + path, token)
            if (response.first == 401 || response.first == 403) {
                val refreshed = refreshToken(baseUrl, token, auth)
                if (refreshed != null) {
                    token = refreshed
                    prefs.edit().putString("flutter.pb_auth", auth.toString()).apply()
                    response = get(baseUrl + path, token)
                }
            }
            if (response.first == 401 || response.first == 403) {
                throw HubException("Opnieuw inloggen in de app", true)
            }
            if (response.first !in 200..299) {
                throw HubException("Hub geeft fout ${response.first}")
            }
            return response.second
        } catch (e: HubException) {
            throw e
        } catch (_: Exception) {
            throw HubException("Hub niet bereikbaar (wifi of VPN aan?)")
        }
    }

    private fun get(url: String, token: String): Pair<Int, String> {
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 8000
            conn.readTimeout = 10000
            conn.setRequestProperty("Authorization", token)
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = stream?.bufferedReader()?.use { it.readText() } ?: ""
            return Pair(code, body)
        } finally {
            conn.disconnect()
        }
    }

    private fun refreshToken(baseUrl: String, token: String, auth: JSONObject): String? {
        val conn = URL("$baseUrl/api/collections/users/auth-refresh").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 8000
            conn.readTimeout = 10000
            conn.setRequestProperty("Authorization", token)
            conn.setRequestProperty("Content-Type", "application/json")
            conn.doOutput = true
            conn.outputStream.use { it.write("{}".toByteArray()) }
            if (conn.responseCode !in 200..299) return null
            val body = conn.inputStream.bufferedReader().use { it.readText() }
            val newToken = JSONObject(body).optString("token")
            if (newToken.isEmpty()) return null
            auth.put("token", newToken)
            return newToken
        } catch (_: Exception) {
            return null
        } finally {
            conn.disconnect()
        }
    }
}
