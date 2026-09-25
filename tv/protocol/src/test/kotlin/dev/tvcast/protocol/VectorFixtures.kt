package dev.tvcast.protocol

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * Loads the golden wire vectors from the repo-root `specs/vectors/` directory
 * that both `tv/` and `mac/` are tested against (see specs/README.md). The
 * directory is handed to the test JVM via the `tvcast.specs` system property
 * set in build.gradle.kts, so these tests exercise the *same* files the Mac
 * side will use for T1.2, not a local copy.
 */
object VectorFixtures {

    private val json = Json { ignoreUnknownKeys = true }

    private val specsDir: File by lazy {
        val path = System.getProperty("tvcast.specs")
            ?: error("System property 'tvcast.specs' is not set; see :protocol build.gradle.kts")
        File(path)
    }

    fun vectorFile(name: String): JsonObject {
        val file = File(specsDir, "vectors/$name")
        check(file.exists()) { "Vector file not found: ${file.absolutePath}" }
        return json.parseToJsonElement(file.readText()).jsonObject
    }

    /** `cases` array of a vector file, as raw JsonObjects. */
    fun cases(name: String): List<JsonObject> =
        vectorFile(name)["cases"]!!.jsonArray.map { it.jsonObject }

    /** `stream_chunks.cases` array of control_frames.json. */
    fun streamChunkCases(name: String): List<JsonObject> =
        vectorFile(name)["stream_chunks"]!!.jsonObject["cases"]!!.jsonArray.map { it.jsonObject }
}

fun JsonObject.stringOrNull(key: String): String? = this[key]?.let {
    if (it is kotlinx.serialization.json.JsonNull) null else it.jsonPrimitive.content
}

fun JsonObject.string(key: String): String = this[key]!!.jsonPrimitive.content

fun JsonObject.obj(key: String): JsonObject = this[key]!!.jsonObject

fun JsonObject.objOrNull(key: String): JsonObject? = this[key]?.let {
    if (it is kotlinx.serialization.json.JsonNull) null else it.jsonObject
}

fun JsonElement.asJsonObject(): JsonObject = this.jsonObject
