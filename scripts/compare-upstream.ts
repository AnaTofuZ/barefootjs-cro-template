import { compileJSX } from '@barefootjs/jsx'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { basename, join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { CroTemplateAdapter } from '../src/adapter.ts'

if (!process.argv[2] || process.argv.length < 4) throw new Error('Usage: bun scripts/compare-upstream.ts UPSTREAM_DIR FIXTURE_ID...')
const upstream = resolve(process.argv[2])
const requested = new Set(process.argv.slice(3))
const { jsxFixtures } = await import(pathToFileURL(join(upstream, 'packages/adapter-tests/fixtures/index.ts')).href)
const found = new Set(jsxFixtures.map((f: { id: string }) => f.id))
for (const id of requested) if (!found.has(id)) throw new Error(`Unknown upstream fixture: ${id}`)
const { normalizeHTML, stripConditionalMarkersForCrossAdapter } = await import(pathToFileURL(join(upstream, 'packages/adapter-tests/src/html-normalize.ts')).href)
const { renderHonoComponent } = await import(pathToFileURL(join(upstream, 'packages/adapter-hono/src/test-render.tsx')).href)
const { HonoAdapter } = await import(pathToFileURL(join(upstream, 'packages/adapter-hono/src/adapter/hono-adapter.ts')).href)
const normalize = (s: string) => stripConditionalMarkersForCrossAdapter(normalizeHTML(s))

for (const fixture of jsxFixtures.filter((f: { id: string }) => requested.has(f.id))) {
  const adapter = new CroTemplateAdapter()
  mkdirSync(join(import.meta.dir, '../test-results'), { recursive: true })
  const directory = mkdtempSync(join(import.meta.dir, '../test-results/cro-fixture-'))
  const sources = [...Object.entries(fixture.components ?? {}), ['component.tsx', fixture.source]] as [string, string][]
  let component = fixture.componentName as string | undefined
  try {
    for (const [filename, source] of sources) {
      const result = compileJSX(source.trimStart(), filename, { adapter, siblingTemplatesRegistered: Boolean(fixture.components) })
      const errors = result.errors.filter((e: { severity: string }) => e.severity === 'error')
      if (errors.length) throw new Error(errors.map((e: { message: string }) => e.message).join('; '))
      for (const file of result.files.filter(f => f.type === 'markedTemplate')) {
        writeFileSync(join(directory, `${file.componentName}.crotmp`), file.content)
        if (filename === 'component.tsx' && !fixture.componentName) component = file.componentName
      }
    }
    if (!component) throw new Error('no component')
    writeFileSync(join(directory, 'manifests.json'), JSON.stringify(adapter.manifests))
    writeFileSync(join(directory, 'props.json'), JSON.stringify(fixture.props ?? {}))
    const process = Bun.spawn(['docker', 'run', '--rm', '-v', `${import.meta.dir}/..:/app`, 'barefootjs-cro', 'raku', 'scripts/render-fixture.raku', `/app/test-results/${basename(directory)}`, component], { stdout: 'pipe', stderr: 'pipe' })
    const [html, stderr] = await Promise.all([new Response(process.stdout).text(), new Response(process.stderr).text()])
    if (await process.exited) throw new Error(stderr.trim())
    {
      let actual = normalize(html)
      const expected = normalize(await renderHonoComponent({ source: fixture.source, adapter: new HonoAdapter(), props: fixture.props, components: fixture.components, componentName: fixture.componentName }))
      const firstScope = expected.match(/bf-s="([^"]+)"/)?.[1]
      if (firstScope?.endsWith('_*')) actual = actual.replace(/bf-s="test((?:_s\d+)*)"/g, `bf-s="${firstScope}$1"`)
      if (actual !== expected) throw new Error(`HTML differs\nactual: ${actual}\nexpected: ${expected}`)
    }
    console.log(`PASS ${fixture.id}`)
  } catch (error) {
    console.error(`FAIL ${fixture.id}: ${error}`)
    process.exitCode = 1
  } finally {
    rmSync(directory, { recursive: true, force: true })
  }
}
