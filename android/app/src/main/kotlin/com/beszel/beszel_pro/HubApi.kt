package com.beszel.beszel_pro

import android.content.Context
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

    class HubException(message: String) : Exception(message)

    data class Sys(
        val id: String,
        val name: String,
        val status: String,
        val cpu: Double?,
        val mem: Double?,
        val disk: Double?,
        val temp: Double?,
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
                )
            )
        }
        return out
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

    private fun authedGet(context: Context, path: String): String {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val baseUrl = prefs.getString("flutter.pb_url", null)?.trim()?.trimEnd('/')
        val authRaw = prefs.getString("flutter.pb_auth", null)
        if (baseUrl.isNullOrEmpty() || authRaw.isNullOrEmpty()) {
            throw HubException("Open de app en log eerst in")
        }
        val auth: JSONObject? = try {
            JSONObject(authRaw)
        } catch (_: Exception) {
            null
        }
        if (auth == null) throw HubException("Open de app en log eerst in")
        var token = auth.optString("token")
        if (token.isEmpty()) throw HubException("Open de app en log eerst in")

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
                throw HubException("Opnieuw inloggen in de app")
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
