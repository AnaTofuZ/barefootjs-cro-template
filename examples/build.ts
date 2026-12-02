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
const list = new CroTemplateAdapter()
const listSource = readFileSync(new URL('./List.tsx', import.meta.url), 'utf8')
const listResult = compileJSX(listSource, 'List.tsx', { adapter: list })
if (listResult.errors.length) throw new Error(listResult.errors.map(e => e.message).join('\n'))
writeFileSync(new URL('./generated/List.crotmp', import.meta.url), listResult.files.find(f => f.type === 'markedTemplate')!.content)
writeFileSync(new URL('./generated/List.json', import.meta.url), JSON.stringify(list.manifest, null, 2))
const nested = new CroTemplateAdapter()
const nestedSource = readFileSync(new URL('./Nested.tsx', import.meta.url), 'utf8')
const nestedResult = compileJSX(nestedSource, 'Nested.tsx', { adapter: nested })
if (nestedResult.errors.length) throw new Error(nestedResult.errors.map(e => e.message).join('\n'))
for (const file of nestedResult.files.filter(f => f.type === 'markedTemplate')) {
  writeFileSync(new URL(`./generated/${file.componentName}.crotmp`, import.meta.url), file.content)
}
writeFileSync(new URL('./generated/Nested.json', import.meta.url), JSON.stringify(nested.manifests, null, 2))
const bundled = await Bun.build({
  entrypoints: [new URL('./generated/Counter.client.js', import.meta.url).pathname],
  outdir: new URL('./generated/public/', import.meta.url).pathname,
  naming: 'Counter.client.js',
  target: 'browser',
})
if (!bundled.success) throw new Error(bundled.logs.map(log => log.message).join('\n'))
