import { BaseAdapter, parseExpression } from '@barefootjs/jsx'
import type {
  AdapterGenerateOptions, AdapterOutput, ComponentIR, IRNode, IRElement,
  IRExpression, IRConditional, IRLoop, IRComponent, ParsedExpr,
} from '@barefootjs/jsx'

type Seed = { name: string; from?: string; value?: string | number | boolean | null; expr?: ParsedExpr }
export type CroManifest = { component: string; defaults: Seed[]; signals: Seed[]; expressions: Record<string, { ast: ParsedExpr; rows: string[] }> }

const html = (s: string) => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;')
const voidTags = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr'])

export class CroTemplateAdapter extends BaseAdapter {
  name = 'cro-template'
  extension = '.crotmp'
  manifest: CroManifest = { component: '', defaults: [], signals: [], expressions: {} }
  private props = new Set<string>()
  private signals = new Set<string>()
  private rows: string[] = []

  generate(ir: ComponentIR, options: AdapterGenerateOptions = {}): AdapterOutput {
    this.props = new Set(ir.metadata.propsParams.map(p => p.name))
    this.signals = new Set(ir.metadata.signals.map(s => s.getter))
    this.rows = []
    this.manifest = {
      component: ir.metadata.componentName,
      defaults: ir.metadata.propsParams.filter(p => p.defaultValue !== undefined).map(p => this.seed(p.name, p.defaultValue!)),
      signals: ir.metadata.signals.map(s => this.seed(s.getter, s.initialValue)),
      expressions: {},
    }
    if (ir.metadata.memos.length) throw new Error('Cro adapter: createMemo is not supported yet')
    const body = this.renderNode(ir.root)
    const scripts = options.skipScriptRegistration ? '' : (options.scriptAssets ?? []).map(src => `<script type="module" src="${html(src)}"></script>`).join('')
    const template = body + scripts
    return {
      template,
      extension: this.extension,
      sections: { imports: '', types: '', component: template, defaultExport: '' },
    }
  }

  private seed(name: string, expression: string): Seed {
    const source = expression.trim()
    if (this.props.has(source)) return { name, from: source }
    if (/^(?:-?\d+(?:\.\d+)?|true|false|null|"(?:[^"\\]|\\.)*"|'[^']*')$/.test(source)) {
      return { name, value: source.startsWith("'") ? source.slice(1, -1) : JSON.parse(source) }
    }
    const expr = parseExpression(source)
    if (expr.kind === 'unsupported') throw new Error(`Cro adapter: unsupported initial value ${source}`)
    return { name, expr }
  }

  private register(source: string, parsed?: ParsedExpr): string {
    const ast = parsed ?? parseExpression(source)
    if (ast.kind === 'unsupported') throw new Error(`Cro adapter: unsupported expression ${source}`)
    const id = `e${Object.keys(this.manifest.expressions).length}`
    this.manifest.expressions[id] = { ast, rows: [...this.rows] }
    return `.bf.eval('${id}'${this.rows.map(row => `, $${row}`).join('')})`
  }

  private ref(source: string): string {
    let s = source.trim().replace(/^props\./, '')
    const getter = s.match(/^([A-Za-z_$][\w$]*)\(\)$/)
    if (getter && this.signals.has(getter[1])) s = getter[1]
    const parts = s.split('.')
    if (this.rows.includes(s)) return `<$${s}>`
    if (parts.length === 1 && (this.props.has(s) || this.signals.has(s))) return `<.${s}>`
    if (this.rows.includes(parts[0]) && parts.length > 1 && parts.every(p => /^[A-Za-z_][\w-]*$/.test(p))) return `<$${parts.join('.')}>`
    if (this.props.has(parts[0]) && parts.length > 1 && parts.every(p => /^[A-Za-z_][\w-]*$/.test(p))) return `<.${parts.join('.')}>`
    throw new Error(`Cro adapter: unsupported expression ${source}`)
  }

  private condition(source: string): string {
    const negated = source.trim().startsWith('!')
    const ref = this.ref(negated ? source.trim().slice(1) : source)
    return `${negated ? '!' : '?'}${ref.slice(1, -1)}`
  }

  renderNode(node: IRNode): string {
    switch (node.type) {
      case 'element': return this.renderElement(node)
      case 'text': return node.value
      case 'expression': return this.renderExpression(node)
      case 'conditional': return this.renderConditional(node)
      case 'loop': return this.renderLoop(node)
      case 'fragment': return this.renderChildren(node.children)
      case 'component': return this.renderComponent(node)
      case 'slot': return '<.children>'
      default: throw new Error(`Cro adapter: unsupported node ${node.type}`)
    }
  }

  renderElement(element: IRElement): string {
    if (element.rawTextHost || element.rawTextContent) throw new Error('Cro adapter: raw text elements are not supported yet')
    const attrs: string[] = []
    for (const attr of element.attrs) {
      if (attr.clientOnly || attr.name === 'key') continue
      const name = attr.name === 'className' ? 'class' : attr.name
      switch (attr.value.kind) {
        case 'literal': attrs.push(`${name}="${html(attr.value.value)}"`); break
        case 'boolean-attr': attrs.push(name); break
        case 'expression': {
          let value: string
          try { value = this.ref(attr.value.expr) }
          catch { value = `<${this.register(attr.value.expr, attr.value.parsed)}>` }
          attrs.push(`${name}="${value}"`)
          break
        }
        default: throw new Error(`Cro adapter: unsupported ${attr.value.kind} attribute`)
      }
    }
    if (element.needsScope) attrs.push(this.renderScopeMarker(''))
    if (element.slotId) attrs.push(this.renderSlotMarker(element.slotId))
    if (element.keyAttr?.value) attrs.push(`${element.keyAttr.name}="${this.ref(element.keyAttr.value)}"`)
    const start = `<${element.tag}${attrs.length ? ' ' + attrs.join(' ') : ''}>`
    return voidTags.has(element.tag) ? start : `${start}${this.renderChildren(element.children)}</${element.tag}>`
  }

  renderExpression(expr: IRExpression): string {
    if (expr.clientOnly || expr.expr === 'null' || expr.expr === 'undefined') return ''
    if (/^'[^'\\]*'$/.test(expr.expr)) return html(expr.expr.slice(1, -1))
    if (/^"(?:[^"\\]|\\.)*"$/.test(expr.expr)) return html(JSON.parse(expr.expr))
    let value: string
    try { value = this.ref(expr.expr) }
    catch { value = `<${this.register(expr.expr, expr.parsed)}>` }
    return expr.reactive && expr.slotId ? `<!--bf:${expr.slotId}-->${value}<!--/-->` : value
  }

  renderConditional(cond: IRConditional): string {
    if (cond.clientOnly) return ''
    let test: string
    try { test = this.condition(cond.condition) }
    catch { test = `?{ ${this.register(cond.condition, cond.parsedCondition)} }` }
    const yes = this.renderNode(cond.whenTrue)
    const no = this.renderNode(cond.whenFalse)
    const marker = cond.slotId ? `<!--bf-cond-start:${cond.slotId}-->` : ''
    const end = cond.slotId ? `<!--bf-cond-end:${cond.slotId}-->` : ''
    return `${marker}<${test}>${yes}</${test[0]}>${no ? `<!>${no}</!>` : ''}${end}`
  }

  renderLoop(loop: IRLoop): string {
    if (loop.method || loop.index || loop.preamble) throw new Error('Cro adapter: this loop form is not supported yet')
    let source: string
    try { source = this.ref(loop.array) }
    catch { source = `<${this.register(loop.array, loop.arrayParsed)}>` }
    this.rows.push(loop.param)
    const body = this.renderChildren(loop.children)
    this.rows.pop()
    return `<!--bf-loop:${loop.markerId}--><@${source.slice(1, -1)} : $${loop.param}>${body}</@><!--bf-/loop:${loop.markerId}-->`
  }

  renderComponent(comp: IRComponent): string { throw new Error(`Cro adapter: nested component ${comp.name} is not supported yet`) }
  renderScopeMarker(_instanceIdExpr: string): string { return 'bf-s="<.bfScope>" bf-r bf-p="<.bfProps>"' }
  renderSlotMarker(slotId: string): string { return `bf="${slotId}"` }
  renderCondMarker(condId: string): string { return `bf-c="${condId}"` }
}
