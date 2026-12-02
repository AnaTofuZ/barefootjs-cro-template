export function List({ items }: { items: { id: string; price: number }[] }) {
  return <ul>{items.map(item => <li key={item.id}>{item.price * 2}</li>)}</ul>
}
