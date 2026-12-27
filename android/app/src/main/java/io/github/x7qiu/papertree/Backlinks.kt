package io.github.x7qiu.papertree

import org.commonmark.node.*
import org.commonmark.parser.Parser

private val paperLink =
    Regex(
        "papertree://paper/([a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12})",
        RegexOption.IGNORE_CASE,
    )

fun linkedID(url: String): String? = paperLink.matchEntire(url)?.groupValues?.get(1)?.lowercase()

data class Backlink(
    val source: String,
    val target: String,
    val heading: String,
    val excerpt: String,
    val occurrence: Int,
)

private val parser = Parser.builder().build()

// Use the Markdown AST so code samples, raw URLs and images never create backlinks.
// An occurrence is relative to one destination, not to all links in a note.
fun backlinksFor(papers: List<Paper>): Map<String, List<Backlink>> {
    val active = papers.filterNot { it.hidden }.associateBy { it.key }
    val results = mutableListOf<Backlink>()
    for (paper in active.values) {
        if (!paper.notes.contains("papertree://paper/", true)) continue
        val counts = mutableMapOf<String, Int>()
        var section = ""
        parser
            .parse(paper.notes)
            .accept(
                object : AbstractVisitor() {
                    override fun visit(heading: Heading) = block(heading)

                    override fun visit(paragraph: Paragraph) = block(paragraph)

                    private fun block(node: Node) {
                        val text = StringBuilder()
                        val targets = mutableMapOf<String, Pair<Int, Int>>()
                        val inline =
                            object : AbstractVisitor() {
                                override fun visit(item: Text) {
                                    text.append(item.literal)
                                }

                                override fun visit(item: Code) {
                                    text.append(item.literal)
                                }

                                override fun visit(item: SoftLineBreak) {
                                    text.append(' ')
                                }

                                override fun visit(item: HardLineBreak) {
                                    text.append(' ')
                                }

                                override fun visit(item: Image) {}

                                override fun visit(item: Link) {
                                    linkedID(item.destination)?.let { id ->
                                        val target = paper.root + ":" + id
                                        if (target != paper.key && target in active) {
                                            val n = counts[target] ?: 0
                                            counts[target] = n + 1
                                            targets.putIfAbsent(target, n to text.length)
                                        }
                                    }
                                    visitChildren(item)
                                }
                            }
                        node.accept(inline)
                        if (node is Heading) section = text.toString().trim().take(120)
                        for ((target, place) in targets) {
                            val (occurrence, offset) = place
                            val start = (offset - 95).coerceAtLeast(0)
                            val end = (start + 240).coerceAtMost(text.length)
                            val excerpt =
                                (if (start > 0) "…" else "") +
                                    text.substring(start, end).trim() +
                                    (if (end < text.length) "…" else "")
                            results += Backlink(paper.key, target, section, excerpt, occurrence)
                        }
                    }
                }
            )
    }
    return results.groupBy { it.target }
}
