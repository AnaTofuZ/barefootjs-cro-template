'use client'
import { createSignal } from '@barefootjs/client'

export function Counter({ initial = 0 }: { initial?: number }) {
  const [count, setCount] = createSignal(initial)
  return <div><p>{count()}</p><button onClick={() => setCount(n => n + 1)}>+1</button></div>
}
