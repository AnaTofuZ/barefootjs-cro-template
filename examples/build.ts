import { compileJSX } from '@barefootjs/jsx'
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { CroTemplateAdapter } from '../src/adapter.ts'

const adapter = new CroTemplateAdapter()
const source = readFileSync(new URL('./Counter.tsx', import.meta.url), 'utf8')
const result = compileJSX(source, 'Counter.tsx', { adapter, scriptAssets: ['/Counter.client.js'] })
if (result.errors.length) throw new Error(result.errors.map(e => e.message).join('\n'))
mkdirSync(new URL('./generated/', import.meta.url), { recursive: true })
for (const file of result.files) {
  if (file.type === 'markedTemplate') writeFileSync(new URL('./generated/Counter.crotmp', import.meta.url), file.content)
  if (file.type === 'clientJs') writeFileSync(new URL('./generated/Counter.client.js', import.meta.url), file.content)
}
writeFileSync(new URL('./generated/Counter.json', import.meta.url), JSON.stringify(adapter.manifest, null, 2))
const derived = new CroTemplateAdapter()
const derivedSource = readFileSync(new URL('./Derived.tsx', import.meta.url), 'utf8')
const derivedResult = compileJSX(derivedSource, 'Derived.tsx', { adapter: derived })
if (derivedResult.errors.length) throw new Error(derivedResult.errors.map(e => e.message).join('\n'))
writeFileSync(new URL('./generated/Derived.crotmp', import.meta.url), derivedResult.files.find(f => f.type === 'markedTemplate')!.content)
writeFileSync(new URL('./generated/Derived.json', import.meta.url), JSON.stringify(derived.manifest, null, 2))
const bundled = await Bun.build({
  entrypoints: [new URL('./generated/Counter.client.js', import.meta.url).pathname],
  outdir: new URL('./generated/public/', import.meta.url).pathname,
  naming: 'Counter.client.js',
  target: 'browser',
})
if (!bundled.success) throw new Error(bundled.logs.map(log => log.message).join('\n'))
