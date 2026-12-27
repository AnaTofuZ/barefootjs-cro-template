import { compileJSX } from '@barefootjs/jsx'
import { existsSync, readFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { CroTemplateAdapter } from '../../src/adapter.ts'

// The server page renders the example Counter, so run `bun run build:example` first.
if (!existsSync(new URL('../../examples/generated/Counter.crotmp', import.meta.url))) {
  throw new Error('examples/generated/Counter.* is missing: run `bun run build:example` before `bun run build:e2e`')
}

const out = new URL('./generated/', import.meta.url)
mkdirSync(out, { recursive: true })
const adapter = new CroTemplateAdapter()
const result = compileJSX(readFileSync(new URL('./Page.tsx', import.meta.url), 'utf8'), 'Page.tsx', { adapter })
if (result.errors.length) throw new Error(result.errors.map(e => e.message).join('\n'))
writeFileSync(new URL('./Page.crotmp', out), result.files.find(f => f.type === 'markedTemplate')!.content)
writeFileSync(new URL('./Page.json', out), JSON.stringify(adapter.manifest, null, 2))
