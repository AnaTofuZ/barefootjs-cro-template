'use client'
import { createMemo, createSignal } from '@barefootjs/client'

export function Derived({ n = 3 }: { n?: number }) {
  const [count] = createSignal(n + 1)
  const doubled = createMemo(() => count() * 2)
  return <p>{doubled()}</p>
}
