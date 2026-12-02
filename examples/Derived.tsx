'use client'
import { createSignal } from '@barefootjs/client'

export function Derived({ n = 3 }: { n?: number }) {
  const [count] = createSignal(n + 1)
  return <p>{count() * 2}</p>
}
