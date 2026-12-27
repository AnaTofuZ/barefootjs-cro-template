import { test, expect } from 'bun:test'
import { compileJSX } from '@barefootjs/jsx'
import { CroTemplateAdapter } from '../src/adapter.ts'

test('counter emits Cro markup and matching hydration markers', () => {
  const adapter = new CroTemplateAdapter()
  const source = `'use client'; import { createSignal } from '@barefootjs/client';
    export function Counter({ initial = 0 }: { initial?: number }) {
      const [count, setCount] = createSignal(initial)
      return <div><p>{count()}</p><button onClick={() => setCount(count() + 1)}>+</button></div>
    }`
  const result = compileJSX(source, 'Counter.tsx', { adapter, scriptAssets: ['/Counter.client.js'] })
  expect(result.errors).toEqual([])
  const template = result.files.find(f => f.type === 'markedTemplate')!.content
  expect(template).toContain('bf-s="<.bfScope>" <&HTML-AND-JAVASCRIPT(.bf.rootAttrs)>')
  expect(template).toContain("<!--bf:s0--><&HTML-AND-JAVASCRIPT(.bf.text('e0'))><!--/-->")
  expect(template).toContain('<script type="module" src="/Counter.client.js"></script>')
  expect(adapter.manifest).toEqual({ isClientComponent: true, component: 'Counter', propsObjectName: null, propAliases: {}, restProps: [], defaults: [{ name: 'initial', value: 0 }], locals: [], signals: [{ name: 'count', from: 'initial' }], memos: [], contextDefaults: {}, expressions: { e0: { ast: { kind: 'call', callee: { kind: 'identifier', name: 'count' }, args: [], optional: false }, rows: [] } }, attributes: {}, rawTexts: {}, sorts: {}, preambles: {}, providers: {}, children: {} })
})

test('arithmetic expressions are evaluated in Raku', () => {
  const adapter = new CroTemplateAdapter()
  const source = `export function Display({ n }: { n: number }) { return <p>{n + 1}</p> }`
  const result = compileJSX(source, 'Display.tsx', { adapter })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain("<&HTML-AND-JAVASCRIPT(.bf.text('e0'))>")
  expect(adapter.manifest.expressions.e0.ast.kind).toBe('binary')
})

test('prop array maps to Cro iteration', () => {
  const adapter = new CroTemplateAdapter()
  const source = `export function List({ items }: { items: string[] }) { return <ul>{items.map(item => <li key={item}>{item}</li>)}</ul> }`
  const result = compileJSX(source, 'List.tsx', { adapter })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain('<@.items : $item><li data-key="<&HTML-AND-JAVASCRIPT(.bf.keyAttr(\'e0\', $item))>"><!--bf:s0--><&HTML-AND-JAVASCRIPT(.bf.text(\'e1\', $item))><!--/--></li></@>')
})

test('conditional branches use Cro conditions', () => {
  const source = `export function Choice({ ready }: { ready: boolean }) { return <p>{ready ? 'yes' : 'no'}</p> }`
  const result = compileJSX(source, 'Choice.tsx', { adapter: new CroTemplateAdapter() })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain('<?.ready>yes</?><!>no</!>')
})

test('template attributes retain static and escaped dynamic parts', () => {
  const adapter = new CroTemplateAdapter()
  const source = 'export function Label({ name }: { name: string }) { return <p title={`Hello ${name}`}>{name}</p> }'
  const result = compileJSX(source, 'Label.tsx', { adapter })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain('title="<&HTML-AND-JAVASCRIPT(.bf.attr(\'e0\'))>"')
  expect(adapter.manifest.expressions.e0.ast.kind).toBe('template-literal')
})

test('nested JSX children have distinct component ids and escape source text', () => {
  const adapter = new CroTemplateAdapter()
  const source = `function Leaf() { return <b>A &amp; B</b> }
    function Box(props: { children?: unknown }) { return <div>{props.children}</div> }
    export function Host() { return <Box><Leaf /></Box> }`
  const result = compileJSX(source, 'Host.tsx', { adapter })
  expect(result.errors).toEqual([])
  expect(adapter.manifests.Host.children.c0.name).toBe('Box')
  expect(adapter.manifests.Host.children.c1.name).toBe('Leaf')
  expect(adapter.manifests.Host.children.c0.children).toContain(".bf.child('c1')")
  expect(result.files.find(f => f.componentName === 'Leaf')?.content).toContain('A &amp; B')
})

test('child manifests retain each enclosing row key and index binding', () => {
  const adapter = new CroTemplateAdapter()
  const source = `export function Rows({ groups }: { groups: string[][] }) {
    return <main>{groups.map((group, i) => <section key={i}><Label />
      {group.map((item, j) => <Label key={item} />)}</section>)}</main>
  }`
  const result = compileJSX(source, 'Rows.tsx', { adapter })
  expect(result.errors.filter(error => error.severity === 'error')).toEqual([])
  const paths = Object.values(adapter.manifest.children).map(child => child.rowPath)
  expect(paths).toMatchObject([
    [{ key: 'i', index: 'i' }],
    [{ key: 'i', index: 'i' }, { key: 'item', index: 'j' }],
  ])
})

test('detached JSX props receive both enclosing row frames by their captured names', () => {
  const adapter = new CroTemplateAdapter()
  const source = `export function Host({ groups }: { groups: string[][] }) {
    return <main>{groups.map((group, i) => <section key={i}>
      {group.map(item => <Card key={item} header={<Label text={item} />} />)}
    </section>)}</main>
  }`
  const result = compileJSX(source, 'Host.tsx', { adapter })
  expect(result.errors.filter(error => error.severity === 'error')).toEqual([])
  const children = Object.entries(adapter.manifest.children)
  const [labelId, label] = children.find(([, child]) => child.name === 'Label')!
  const card = children.find(([, child]) => child.name === 'Card')![1]
  expect(card.rowFrames).toHaveLength(2)
  expect(label.rows).toEqual(card.rows)
  expect(card.props.find(prop => prop.name === 'header')?.markup)
    .toContain(`.bf.child('${labelId}', ${label.rows.map(name => `.${name}`).join(', ')})`)
})

test('server components emit only server assets and identify their manifest', () => {
  const adapter = new CroTemplateAdapter()
  expect(adapter.serverComponentsStayOnServer).toBe(true)
  const result = compileJSX('export function Page() { return <main /> }', 'Page.tsx', {
    adapter, scriptAssets: ['/Page.client.js'],
  })
  expect(result.errors).toEqual([])
  expect(adapter.manifest.isClientComponent).toBe(false)
  expect(result.files.some(file => file.type === 'clientJs')).toBe(false)
  expect(result.files.find(file => file.type === 'markedTemplate')!.content).not.toContain('<script')
})
