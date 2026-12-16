package com.beszel.beszel_pro

import android.content.Context
import org.json.JSONObject

/**
 * The "needs attention" list for the widget (the same kind of list as the card on Overview).
 * Levels: 2 = red (offline, failing disk, certificate expired), 1 = orange (the rest).
 */
object AttentionData {
    data class Line(val level: Int, val text: String)
    data class Result(val lines: List<Line>, val staleSince: Long?)

    private fun fp(c: Context) = c.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)

    private fun diskLimit(c: Context, id: String): Int = try {
        fp(c).getLong("flutter.disk_alarm_$id", 80L).toInt()
    } catch (_: Throwable) {
        80
    }

    fun compute(c: Context): Result {
        val out = ArrayList<Line>()
        val (systems, staleSince) = HubApi.systemsCached(c)
        val names = HashMap<String, String>()
        for (s in systems) names[s.id] = s.name

        for (s in systems) {
            if (s.status == "paused" || s.status == "pending") continue
            if (s.status == "down") {
                out.add(Line(2, "${s.name}: offline"))
                continue
            }
            val why = ArrayList<String>()
            if ((s.cpu ?: 0.0) >= 90) why.add("CPU ${s.cpu!!.toInt()}%")
            if ((s.mem ?: 0.0) >= 90) why.add("RAM ${s.mem!!.toInt()}%")
            val limit = diskLimit(c, s.id)
            if ((s.disk ?: 0.0) >= (if (limit > 0) limit else 90)) why.add("schijf ${s.disk!!.toInt()}%")
            if ((s.temp ?: 0.0) >= 85) why.add("${s.temp!!.toInt()} °C")
            if (why.isNotEmpty()) out.add(Line(1, "${s.name}: ${why.joinToString(", ")}"))
        }

        // Failing disks (S.M.A.R.T.).
        try {
            val body = HubApi.authedGet(
                c, "/api/collections/smart_devices/records?perPage=200&fields=system,name,model,state"
            )
            val items = JSONObject(body).optJSONArray("items")
            if (items != null) {
                for (i in 0 until items.length()) {
                    val o = items.getJSONObject(i)
                    val state = o.optString("state")
                    if (state.uppercase().contains("FAIL")) {
                        val disk = o.optString("model").ifEmpty { o.optString("name") }
                        out.add(Line(2, "${names[o.optString("system")] ?: "Server"}: schijf $disk S.M.A.R.T. $state"))
                    }
                }
            }
        } catch (_: Exception) {
        }

        // Containers with an update (newest report per server only, like the app does).
        try {
            val body = HubApi.authedGet(
                c, "/api/collections/containers/records?perPage=1000&fields=system,updatable,updated"
            )
            val items = JSONObject(body).optJSONArray("items")
            if (items != null) {
                val newest = HashMap<String, Long>()
                for (i in 0 until items.length()) {
                    val o = items.getJSONObject(i)
                    val sys = o.optString("system")
                    newest[sys] = maxOf(newest[sys] ?: 0L, o.optLong("updated", 0L))
                }
                val count = HashMap<String, Int>()
                for (i in 0 until items.length()) {
                    val o = items.getJSONObject(i)
                    val sys = o.optString("system")
                    val fresh = (newest[sys] ?: 0L) - o.optLong("updated", 0L) <= 70_000L
                    if (fresh && o.optBoolean("updatable", false)) count[sys] = (count[sys] ?: 0) + 1
                }
                for ((sys, n) in count) {
                    out.add(Line(1, "${names[sys] ?: "Server"}: $n containers met update"))
                }
            }
        } catch (_: Exception) {
        }

        // Security updates.
        for (s in systems) {
            val n = s.secUpdates ?: 0
            if (n > 0 && s.status == "up") out.add(Line(1, "${s.name}: $n beveiligingsupdates"))
        }

        // Restart needed (checked by the app over SSH, so only as fresh as the last time the app ran).
        try {
            val names2 = fp(c).getString("flutter.reboot_names", "") ?: ""
            for (n in names2.split("\n")) if (n.isNotBlank()) out.add(Line(1, "$n: herstart nodig"))
        } catch (_: Throwable) {
        }

        // Backups.
        try {
            val raw = BackupCheck.status(c)
            if (raw.isNotEmpty()) {
                val lines = JSONObject(raw).optJSONArray("lines")
                if (lines != null) {
                    for (i in 0 until lines.length()) {
                        val l = lines.getJSONObject(i)
                        if (l.optBoolean("bad")) {
                            val note = l.optString("note")
                            out.add(Line(1, "Backup: ${l.optString("name")}" + if (note.isNotEmpty()) " ($note)" else ""))
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }

        // Certificates (from the background check).
        val certs = c.getSharedPreferences("haven_health", Context.MODE_PRIVATE).getString("cert_lines", "") ?: ""
        for (l in certs.split("\n")) {
            if (l.isNotBlank()) out.add(Line(if (l.contains("verlopen")) 2 else 1, l))
        }

        out.sortByDescending { it.level }
        return Result(out, staleSince)
    }
}
