import { build } from "esbuild"
import { readFile, writeFile } from "node:fs/promises"

const { metafile } = await build({
  entryPoints: ["editor.mjs"],
  bundle: true,
  minify: true,
  format: "iife",
  target: "safari17",
  metafile: true,
  outfile: "../Resources/Web/editor.min.js",
})

// Keep notices for exactly the packages linked into the offline bundle.
const folders = new Set(
  Object.keys(metafile.inputs)
    .filter((path) => path.startsWith("node_modules/"))
    .map((path) =>
      path
        .split("/")
        .slice(0, path.startsWith("node_modules/@") ? 3 : 2)
        .join("/"),
    ),
)
const notices = []
for (const folder of [...folders].sort()) {
  const info = JSON.parse(await readFile(folder + "/package.json", "utf8"))
  const license = await readFile(folder + "/LICENSE", "utf8").catch(() =>
    readFile(folder + "/LICENSE.md", "utf8"),
  )
  notices.push(info.name + " " + info.version + "\n\n" + license.trim())
}
await writeFile(
  "../Resources/Web/LICENSE-editor",
  notices.join("\n\n----------------------------------------\n\n") + "\n",
)
