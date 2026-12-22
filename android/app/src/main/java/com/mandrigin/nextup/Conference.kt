package com.mandrigin.nextup

import java.net.URI
import java.net.URLEncoder
import java.net.URLDecoder

private val urls = Regex("""https://[^\s<>"']+""", RegexOption.IGNORE_CASE)
private val meetPath = Regex("""/(?:[a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/[\w-]+)/?""")

fun conferenceLink(vararg fields: String?): String? {
    for (field in fields.filterNotNull()) {
        for (match in urls.findAll(field.replace("&amp;", "&"))) {
            val text = match.value.trimEnd('.', ',', ';', ')')
            val uri = runCatching { URI(text) }.getOrNull() ?: continue
            val host = uri.host?.lowercase() ?: continue
            if (uri.rawUserInfo != null || uri.port !in listOf(-1, 443)) continue
            val path = uri.rawPath.lowercase()
            fun domain(base: String) = host == base || host.endsWith(".$base")
            val valid = when {
                host == "meet.google.com" -> meetPath.matches(path)
                host in setOf("teams.microsoft.com", "teams.cloud.microsoft", "teams.live.com") ->
                    path.startsWith("/l/meetup-join/") || path.startsWith("/meet/")
                domain("zoom.us") || domain("zoom.com") || domain("zoomgov.com") ->
                    listOf("/j/", "/my/", "/s/", "/w/", "/wc/").any(path::startsWith)
                domain("webex.com") -> listOf("/meet/", "/join/", "/j.php").any(path::contains)
                else -> false
            }
            if (valid) return text
        }
    }
    return null
}

fun joinUrl(link: String, account: String): String? {
    if (conferenceLink(link) != link) return null
    val uri = URI(link)
    if (!uri.host.equals("meet.google.com", true) || !account.contains('@')) return link
    val params = uri.rawQuery.orEmpty().split('&').filter {
        it.isNotBlank() && !URLDecoder.decode(it.substringBefore('='), "UTF-8").equals("authuser", true)
    } + ("authuser=" + URLEncoder.encode(account, "UTF-8"))
    return "https://meet.google.com" + uri.rawPath + "?" + params.joinToString("&") +
        (uri.rawFragment?.let { "#$it" } ?: "")
}
