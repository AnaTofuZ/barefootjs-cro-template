import { Counter } from '../../examples/Counter'

// A server component (no "use client") that renders a client component and
// holds a prop that must never reach the browser.
export function Page({ initial }: { initial: number; secret: string }) {
  return <main><Counter initial={initial} /></main>
}
