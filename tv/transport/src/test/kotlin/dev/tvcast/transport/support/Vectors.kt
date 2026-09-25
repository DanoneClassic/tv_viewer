package dev.tvcast.transport.support

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import java.io.File

/** Reads a golden vector file from the shared repo-root specs/vectors/ directory. */
fun vectorCases(fileName: String): List<JsonObject> {
    val specs = System.getProperty("tvcast.specs") ?: error("system property tvcast.specs is not set")
    val root = Json.parseToJsonElement(File(specs, "vectors/$fileName").readText(Charsets.UTF_8)).jsonObject
    return root.getValue("cases").jsonArray.map { it.jsonObject }.also { check(it.isNotEmpty()) }
}
