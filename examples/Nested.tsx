export function Child({ label }: { label: string }) {
  return <span>{label}</span>
}

export function Parent({ name }: { name: string }) {
  return <div><Child label={name} /></div>
}
