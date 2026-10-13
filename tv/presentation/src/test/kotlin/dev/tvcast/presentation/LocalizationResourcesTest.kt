package dev.tvcast.presentation

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import org.w3c.dom.Element
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** The English and Russian resources of the TV apps must stay in step; they are parsed straight from the XML. */
class LocalizationResourcesTest {
    private sealed interface Entry {
        data class Text(val value: String) : Entry
        data class Plural(val forms: Map<String, String>) : Entry
    }

    private fun elements(module: String, folder: String): List<Element> {
        val file = File("../$module/src/main/res/$folder/strings.xml")
        // A module with nothing to translate (only the brand name) needs no values-ru; the key comparison still catches a missing one.
        if (!file.exists() && folder != "values") return emptyList()
        require(file.exists()) { "${file.path} is missing" }
        val root = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).documentElement
        return (0 until root.childNodes.length).mapNotNull { root.childNodes.item(it) as? Element }
    }

    private fun entry(node: Element): Entry = when (node.tagName) {
        "string" -> Entry.Text(node.textContent)
        "plurals" -> {
            val items = node.getElementsByTagName("item")
            Entry.Plural((0 until items.length).associate { (items.item(it) as Element).let { i -> i.getAttribute("quantity") to i.textContent } })
        }
        else -> error("unexpected <${node.tagName}>")
    }

    /** Every resource of the folder, by name. */
    private fun resources(module: String, folder: String): Map<String, Entry> =
        elements(module, folder).associate { it.getAttribute("name") to entry(it) }

    /** Only what has to be translated: the brand name is declared `translatable="false"`. */
    private fun translatable(module: String, folder: String): Map<String, Entry> =
        elements(module, folder).filter { it.getAttribute("translatable") != "false" }
            .associate { it.getAttribute("name") to entry(it) }

    private fun specifiers(text: String): List<String> =
        Regex("%(?:\\d+\\$)?[-#+ 0,(]*\\d*(?:\\.\\d+)?[a-zA-Z]").findAll(text.replace("%%", "")).map { it.value }.toList()

    private fun texts(entry: Entry): List<String> = when (entry) {
        is Entry.Text -> listOf(entry.value)
        is Entry.Plural -> entry.forms.values.toList()
    }

    @ParameterizedTest
    @ValueSource(strings = ["presentation", "app"])
    fun englishAndRussianDefineTheSameNamesOfTheSameKind(module: String) {
        val english = translatable(module, "values")
        val russian = translatable(module, "values-ru")
        assertThat(russian.keys).isEqualTo(english.keys)
        english.forEach { (name, entry) -> assertThat(russian.getValue(name)::class).describedAs(name).isEqualTo(entry::class) }
    }

    @ParameterizedTest
    @ValueSource(strings = ["presentation", "app"])
    fun placeholdersMatchBetweenLanguages(module: String) {
        val english = translatable(module, "values")
        val russian = translatable(module, "values-ru")
        english.forEach { (name, entry) ->
            val expected = texts(entry).map { specifiers(it).sorted() }.distinct()
            texts(russian.getValue(name)).forEach { assertThat(specifiers(it).sorted()).describedAs(name).isIn(expected) }
        }
    }

    @ParameterizedTest
    @ValueSource(strings = ["presentation", "app"])
    fun placeholdersAreNumberedSoTranslationsMayReorderThem(module: String) {
        listOf("values", "values-ru").forEach { folder ->
            resources(module, folder).forEach { (name, entry) ->
                texts(entry).forEach { text ->
                    assertThat(specifiers(text)).describedAs("$folder $name").allMatch { Regex("%\\d+\\$.*").matches(it) }
                }
            }
        }
    }

    /** A number in a plain string cannot take the right Russian form ("1 секунду", "2 секунды", "5 секунд"). */
    @ParameterizedTest
    @ValueSource(strings = ["presentation", "app"])
    fun countsAreWrittenAsPluralsNotPlainStrings(module: String) {
        listOf("values", "values-ru").forEach { folder ->
            resources(module, folder).forEach { (name, entry) ->
                if (entry is Entry.Text) {
                    assertThat(specifiers(entry.value)).describedAs("$folder $name").noneMatch { it.endsWith("d") }
                }
            }
        }
    }

    @Test
    fun russianPluralsHaveEveryForm() {
        resources("presentation", "values-ru").filterValues { it is Entry.Plural }.forEach { (name, entry) ->
            assertThat((entry as Entry.Plural).forms.keys).describedAs(name).containsExactlyInAnyOrder("one", "few", "many", "other")
        }
    }

    @Test
    fun englishPluralsHaveOneAndOther() {
        resources("presentation", "values").filterValues { it is Entry.Plural }.forEach { (name, entry) ->
            assertThat((entry as Entry.Plural).forms.keys).describedAs(name).containsExactlyInAnyOrder("one", "other")
        }
    }

    @Test
    fun theRetryCountdownIsAPlural() {
        assertThat(resources("presentation", "values")["error_retry_in"]).isInstanceOf(Entry.Plural::class.java)
    }

    /** The HUD writes its numbers itself (locale decimals), so each row takes one string argument, and a plain string stays free of %d. */
    @Test
    fun everyHudRowHasALabelWithOneNumberArgumentInBothLanguages() {
        listOf("values", "values-ru").forEach { folder ->
            val resources = resources("presentation", folder)
            HudLabel.entries.forEach { label ->
                val entry = resources["hud_${label.name.lowercase()}"]
                assertThat(entry).describedAs("$folder hud_${label.name.lowercase()}").isInstanceOf(Entry.Text::class.java)
                assertThat(specifiers((entry as Entry.Text).value)).describedAs("$folder $label").containsExactly("%1\$s")
            }
            assertThat(resources["hud_waiting"]).describedAs("$folder hud_waiting").isInstanceOf(Entry.Text::class.java)
        }
    }

    @Test
    fun noTranslationIsBlank() {
        listOf("values", "values-ru").forEach { folder ->
            resources("presentation", folder).forEach { (name, entry) ->
                assertThat(texts(entry)).describedAs("$folder $name").allMatch { it.isNotBlank() }
            }
        }
    }
}
