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
  expect(template).toContain('bf-s="<.bfScope>" bf-r bf-p="<.bfProps>"')
  expect(template).toContain('<!--bf:s0--><.count><!--/-->')
  expect(template).toContain('<script type="module" src="/Counter.client.js"></script>')
  expect(adapter.manifest).toEqual({ component: 'Counter', defaults: [{ name: 'initial', value: 0 }], signals: [{ name: 'count', from: 'initial' }], expressions: {} })
})

test('arithmetic expressions are evaluated in Raku', () => {
  const adapter = new CroTemplateAdapter()
  const source = `export function Display({ n }: { n: number }) { return <p>{n + 1}</p> }`
  const result = compileJSX(source, 'Display.tsx', { adapter })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain("<.bf.eval('e0')>")
  expect(adapter.manifest.expressions.e0.ast.kind).toBe('binary')
})

test('prop array maps to Cro iteration', () => {
  const adapter = new CroTemplateAdapter()
  const source = `export function List({ items }: { items: string[] }) { return <ul>{items.map(item => <li key={item}>{item}</li>)}</ul> }`
  const result = compileJSX(source, 'List.tsx', { adapter })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain('<@.items : $item><li data-key="<$item>"><$item></li></@>')
})

test('conditional branches use Cro conditions', () => {
  const source = `export function Choice({ ready }: { ready: boolean }) { return <p>{ready ? 'yes' : 'no'}</p> }`
  const result = compileJSX(source, 'Choice.tsx', { adapter: new CroTemplateAdapter() })
  expect(result.errors).toEqual([])
  expect(result.files.find(f => f.type === 'markedTemplate')!.content).toContain('<?.ready>yes</?><!>no</!>')
})
