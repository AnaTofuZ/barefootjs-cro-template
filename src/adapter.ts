import { BaseAdapter, containsComponentCall, derivesScopeFromSlot, parseExpression } from '@barefootjs/jsx'
import { toHTMLAttrName, toSpreadAttrName } from '@barefootjs/shared'
import type {
  AdapterGenerateOptions, AdapterOutput, ComponentIR, IRNode, IRElement,
  IRExpression, IRConditional, IRLoop, IRComponent, IRTemplatePart, ParsedExpr, AttrValue,
  IRProvider,
  IRIfStatement,
} from '@barefootjs/jsx'

type Seed = { name: string; from?: string; value?: string | number | boolean | null; expr?: ParsedExpr; markup?: string }
type Child = { name: string; slotId: string | null; props: Seed[]; rows: string[]; rowPath?: IRComponent['rowPath']; rowFrames?: string[]; deriveScope: boolean; children?: string }

// Hidden row entry that carries a loop's scope, so a child component can derive its row key.
const ROW_FRAME = '_bfScopeRow'
type RawText = { tag: 'style' | 'script'; rows: string[]; parts: ({ text: string } | { ast: ParsedExpr })[] }
type Preamble = { array: ParsedExpr; rows: string[]; param: string; index: string | null; bindings: NonNullable<IRLoop['paramBindings']>; declarations: { name: string; valueParsed: ParsedExpr }[]; filter?: { param: string; predicate: ParsedExpr }; sort?: ParsedExpr; chainOrder?: string; iterationShape?: string; objectIteration?: string }
export type CroManifest = { isClientComponent: boolean; component: string; propsObjectName: string | null; propAliases: Record<string, string>; restProps: { name: string; exclude: string[] }[]; defaults: Seed[]; locals: Seed[]; signals: Seed[]; memos: Seed[]; contextDefaults: Record<string, ParsedExpr>; expressions: Record<string, { ast: ParsedExpr; rows: string[] }>; attributes: Record<string, { rows: string[]; entries: { name: string; value: AttrValue; skipUndefined?: boolean }[] }>; rawTexts: Record<string, RawText>; sorts: Record<string, { array: ParsedExpr; comparator: ParsedExpr; rows: string[] }>; preambles: Record<string, Preamble>; providers: Record<string, { contextName: string; value: ParsedExpr; rows: string[]; children: string }>; children: Record<string, Child> }

const html = (s: string) => s.replaceAll('&', '&amp;').replaceAll('"', '&quot;').replaceAll('<', '&lt;').replaceAll('>', '&gt;')
const voidTags = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', 'wbr'])
const booleanAttrs = new Set(['allowFullScreen', 'async', 'autoFocus', 'autoPlay', 'checked', 'controls', 'default', 'defer', 'disabled', 'formNoValidate', 'hidden', 'inert', 'loop', 'multiple', 'muted', 'noModule', 'noValidate', 'open', 'playsInline', 'readOnly', 'required', 'reversed', 'selected'])

export class CroTemplateAdapter extends BaseAdapter {
  name = 'cro-template'
  extension = '.crotmp'
  // The compiler reads this capability from the adapter object.
  serverComponentsStayOnServer = true
  templatesPerComponent = true
  manifest: CroManifest = { isClientComponent: false, component: '', propsObjectName: null, propAliases: {}, restProps: [], defaults: [], locals: [], signals: [], memos: [], contextDefaults: {}, expressions: {}, attributes: {}, rawTexts: {}, sorts: {}, preambles: {}, providers: {}, children: {} }
  manifests: Record<string, CroManifest> = {}
  private props = new Set<string>()
  private propsObjectName: string | null = null
  private signals = new Set<string>()
  private rows: string[] = []
  private rowRefs = new Map<string, string>()
  private slotRows = new Set<string>()
  private reactiveLoopDepth = 0
  private rcdataDepth = 0

  generate(ir: ComponentIR, options: AdapterGenerateOptions = {}): AdapterOutput {
    this.props = new Set(ir.metadata.propsParams.map(p => p.name))
    this.propsObjectName = ir.metadata.propsObjectName
    this.signals = new Set([...ir.metadata.signals.map(s => s.getter), ...ir.metadata.memos.map(m => m.name)])
    this.rows = []
    this.rowRefs.clear()
    this.slotRows.clear()
    this.reactiveLoopDepth = 0
    this.rcdataDepth = 0
    if (ir.metadata.memos.some(m => !m.bodyExpr)) throw new Error('Cro adapter: memo without an expression body is not supported yet')
    const contextDefaults: Record<string, ParsedExpr> = {}
    for (const constant of ir.metadata.localConstants.filter(c => c.systemConstructKind === 'createContext')) {
      if (constant.parsed?.kind !== 'call' || constant.parsed.args.length !== 1) throw new Error(`Cro adapter: unsupported context default ${constant.name}`)
      contextDefaults[constant.name] = constant.parsed.args[0]
    }
    this.manifest = {
      isClientComponent: !!ir.metadata.isClientComponent,
      component: ir.metadata.componentName,
      propsObjectName: ir.metadata.propsObjectName,
      propAliases: Object.fromEntries(ir.metadata.propsParams.filter(p => p.sourceName && p.sourceName !== p.name).map(p => [p.name, p.sourceName!])),
      restProps: ir.metadata.restPropsName ? [{ name: ir.metadata.restPropsName, exclude: ir.metadata.restPropsOmittedKeys ?? ir.metadata.propsParams.map(p => p.sourceName ?? p.name) }] : [],
      defaults: ir.metadata.propsParams.filter(p => p.defaultValue !== undefined).map(p => this.seed(p.name, p.defaultValue!, p.parsed)),
      locals: ir.metadata.localConstants.filter(c => c.value && !c.isJsx && !c.reassigned && c.systemConstructKind !== 'createContext' && !/^\s*(?:\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>/.test(c.value)).map(c => this.seed(c.name, c.value!, c.parsed)),
      signals: ir.metadata.signals.map(s => this.seed(s.getter, s.initialValue, s.parsed)),
      memos: ir.metadata.memos.map(m => this.seed(m.name, m.bodyExpr!)),
      contextDefaults,
      expressions: {},
      attributes: {},
      rawTexts: {},
      sorts: {},
      preambles: {},
      providers: {},
      children: {},
    }
    const body = this.renderNode(ir.root)
    const scripts = !this.manifest.isClientComponent || options.skipScriptRegistration ? '' : (options.scriptAssets ?? []).map(src => `<script type="module" src="${html(src)}"></script>`).join('')
    const template = body + scripts
    this.manifests[ir.metadata.componentName] = this.manifest
    return {
      template,
      extension: this.extension,
      sections: { imports: '', types: '', component: template, defaultExport: '' },
    }
  }

  private seed(name: string, expression: string, parsed?: ParsedExpr): Seed {
    const source = expression.trim()
    if (this.props.has(source)) return { name, from: source }
    if (parsed?.kind === 'literal') return { name, value: parsed.value as Seed['value'] }
    if (/^(?:-?\d+(?:\.\d+)?|true|false|null|"(?:[^"\\]|\\.)*"|'[^']*')$/.test(source)) {
      return { name, value: source.startsWith("'") ? source.slice(1, -1) : JSON.parse(source) }
    }
    const expr = parsed ?? parseExpression(source)
    if (expr.kind === 'unsupported') throw new Error(`Cro adapter: unsupported initial value ${source}`)
    return { name, expr }
  }

  private register(source: string, parsed?: ParsedExpr): string {
    const ast = parsed ?? parseExpression(source)
    if (ast.kind === 'unsupported') throw new Error(`Cro adapter: unsupported expression ${source}`)
    return this.registerAst(ast)
  }

  private registerAst(ast: ParsedExpr): string {
    const id = `e${Object.keys(this.manifest.expressions).length}`
    this.manifest.expressions[id] = { ast, rows: [...this.rows] }
    return `.bf.eval('${id}'${this.rows.map(row => `, ${this.rowArg(row)}`).join('')})`
  }

  private rowArg(row: string): string {
    return this.slotRows.has(row) ? `.${row}` : `$${this.rowRefs.get(row) ?? row}`
  }

  private ref(source: string): string {
    let s = source.trim()
    if (this.propsObjectName && s.startsWith(`${this.propsObjectName}.`)) s = s.slice(this.propsObjectName.length + 1)
    const getter = s.match(/^([A-Za-z_$][\w$]*)\(\)$/)
    if (getter && this.signals.has(getter[1])) s = getter[1]
    const parts = s.split('.')
    if (this.rows.includes(s)) return `<${this.rowArg(s)}>`
    if (parts.length === 1 && (this.props.has(s) || this.signals.has(s))) return `<.${s}>`
    if (this.rows.includes(parts[0]) && parts.length > 1 && parts.every(p => /^[A-Za-z_][\w-]*$/.test(p))) return `<${this.rowArg(parts[0])}.${parts.slice(1).join('.')}>`
    if (this.props.has(parts[0]) && parts.length > 1 && parts.every(p => /^[A-Za-z_][\w-]*$/.test(p))) return `<.${parts.join('.')}>`
    throw new Error(`Cro adapter: unsupported expression ${source}`)
  }

  private condition(source: string): string {
    const negated = source.trim().startsWith('!')
    const ref = this.ref(negated ? source.trim().slice(1) : source)
    return `${negated ? '!' : '?'}${ref.slice(1, -1)}`
  }

  private templateParts(parts: IRTemplatePart[]): string {
    return parts.map(part => {
      if (part.type === 'string') return html(part.value)
      if (part.type === 'expression') {
        return `<&HTML-AND-JAVASCRIPT(${this.register(part.expr, part.parsed).replace('.bf.eval(', '.bf.attr(')})>`
      }
      if (part.type === 'ternary') {
        let test: string
        try { test = this.condition(part.condition) }
        catch { test = `?{ ${this.register(part.condition, part.parsedCondition)} }` }
        return `<${test}>${html(part.whenTrue)}</${test[0]}><!>${html(part.whenFalse)}</!>`
      }
      const ast: ParsedExpr = {
        kind: 'index-access',
        object: { kind: 'object-literal', properties: Object.entries(part.cases).map(([key, value]) => ({ kind: 'prop', key, shorthand: false, value: { kind: 'literal', value, literalType: 'string' } })) },
        index: parseExpression(part.key),
        optional: false,
      }
      return `<&HTML-AND-JAVASCRIPT(${this.registerAst(ast).replace('.bf.eval(', '.bf.attr(')})>`
    }).join('')
  }

  renderNode(node: IRNode): string {
    switch (node.type) {
      case 'element': return this.renderElement(node)
      case 'text': return html(node.value)
      case 'expression': return this.renderExpression(node)
      case 'conditional': return this.renderConditional(node)
      case 'loop': return this.renderLoop(node)
      case 'fragment': return this.withScopeComment(node, this.renderChildren(node.children))
      case 'component': return this.withScopeComment(node, this.renderComponent(node))
      case 'slot': return '<&HTML-AND-JAVASCRIPT(.bf.childrenHtml)>'
      case 'provider': return this.renderProvider(node)
      case 'if-statement': return this.renderIfStatement(node)
      default: throw new Error(`Cro adapter: unsupported node ${node.type}`)
    }
  }

  private renderIfStatement(statement: IRIfStatement): string {
    if (statement.scopeVariables.length) throw new Error('Cro adapter: conditional return with scoped declarations is not supported yet')
    let test: string
    try { test = this.condition(statement.condition) }
    catch { test = `?{ ${this.register(statement.condition, statement.parsedCondition)} }` }
    const yes = this.renderNode(statement.consequent)
    const no = statement.alternate ? this.renderNode(statement.alternate) : ''
    return `<${test}>${yes}</${test[0]}>${no ? `<!>${no}</!>` : ''}`
  }

  private renderProvider(provider: IRProvider): string {
    const value = provider.valueProp.value
    const ast = value.kind === 'expression' ? (value.parsed ?? parseExpression(value.expr))
      : value.kind === 'literal' ? { kind: 'literal', value: value.value, literalType: 'string' } as ParsedExpr
      : null
    if (!ast || ast.kind === 'unsupported') throw new Error(`Cro adapter: unsupported provider value ${provider.contextName}`)
    const id = `v${Object.keys(this.manifest.providers).length}`
    this.manifest.providers[id] = { contextName: provider.contextName, value: ast, rows: [...this.rows], children: this.renderMarkup(provider.children) }
    return `<&HTML-AND-JAVASCRIPT(.bf.provider('${id}'${this.rows.map(row => `, ${this.rowArg(row)}`).join('')}))>`
  }

  renderElement(element: IRElement): string {
    const attrs: string[] = []
    if (element.attrs.some(attr => attr.value.kind === 'spread' || attr.restExpandedKey)) {
      const id = `a${Object.keys(this.manifest.attributes).length}`
      this.manifest.attributes[id] = { rows: [...this.rows], entries: element.attrs.filter(attr => !attr.clientOnly && attr.name !== 'key').map(attr => ({ name: attr.restExpandedKey ? toSpreadAttrName(attr.name) : toHTMLAttrName(attr.name), value: attr.value, ...(attr.restExpandedKey ? { skipUndefined: true } : {}) })) }
      attrs.push(`<&HTML-AND-JAVASCRIPT(.bf.attrs('${id}'${this.rows.map(row => `, ${this.rowArg(row)}`).join('')}))>`)
    } else for (const attr of element.attrs.filter((current, index, all) => !all.slice(index + 1).some(later => !later.clientOnly && later.name.toLowerCase() === current.name.toLowerCase()))) {
      if (attr.clientOnly || attr.name === 'key') continue
      const name = attr.restExpandedKey ? toSpreadAttrName(attr.name) : toHTMLAttrName(attr.name)
      switch (attr.value.kind) {
        case 'literal': attrs.push(`${name}="${html(attr.value.value)}"`); break
        case 'boolean-attr': attrs.push(name); break
        case 'template': attrs.push(`${name}="${this.templateParts(attr.value.parts)}"`); break
        case 'expression': {
          const evalCall = this.register(attr.value.expr, attr.value.parsed)
          if (booleanAttrs.has(name)) {
            attrs.push(`<?{ ${evalCall} }>${name}</?>`)
            break
          }
          attrs.push(`<?{ ${evalCall.replace('.bf.eval(', '.bf.present(')} }>${name}="<&HTML-AND-JAVASCRIPT(${evalCall.replace('.bf.eval(', '.bf.attr(')})>"</?>`)
          break
        }
        default: throw new Error(`Cro adapter: unsupported ${attr.value.kind} attribute`)
      }
    }
    if (element.needsScope) attrs.push(this.renderScopeMarker(''))
    if (element.slotId) attrs.push(this.renderSlotMarker(element.slotId))
    if (element.keyAttr?.value) attrs.push(`${element.keyAttr.name}="<&HTML-AND-JAVASCRIPT(${this.register(element.keyAttr.value).replace('.bf.eval(', '.bf.keyAttr(')})>"`)
    const start = `<${element.tag}${attrs.length ? ' ' + attrs.join(' ') : ''}>`
    if (voidTags.has(element.tag)) return start
    if (element.rawTextContent) {
      const id = `r${Object.keys(this.manifest.rawTexts).length}`
      const parts = element.rawTextContent.map(part => {
        if (part.type === 'text') return { text: part.value }
        if (part.clientOnly) return { text: '' }
        const ast = part.parsed ?? parseExpression(part.expr)
        if (ast.kind === 'unsupported') throw new Error(`Cro adapter: unsupported raw text expression ${part.expr}`)
        return { ast }
      })
      this.manifest.rawTexts[id] = { tag: element.tag as 'style' | 'script', rows: [...this.rows], parts }
      return `${start}<&HTML-AND-JAVASCRIPT(.bf.rawText('${id}'${this.rows.map(row => `, ${this.rowArg(row)}`).join('')}))></${element.tag}>`
    }
    if (element.rawTextHost && (element.tag === 'textarea' || element.tag === 'title')) this.rcdataDepth++
    const children = this.renderChildren(element.children)
    if (element.rawTextHost && (element.tag === 'textarea' || element.tag === 'title')) this.rcdataDepth--
    return `${start}${children}</${element.tag}>`
  }

  renderExpression(expr: IRExpression): string {
    if (expr.clientOnly) return expr.slotId ? `<!--bf:${expr.slotId}--><!--/-->` : ''
    if (expr.expr === 'null' || expr.expr === 'undefined') return ''
    if (expr.expr.trim() === 'children' || (this.propsObjectName && expr.expr.trim() === `${this.propsObjectName}.children`)) return '<&HTML-AND-JAVASCRIPT(.bf.childrenHtml)>'
    const literal = /^'[^'\\]*'$/.test(expr.expr) ? html(expr.expr.slice(1, -1))
      : /^"(?:[^"\\]|\\.)*"$/.test(expr.expr) ? html(JSON.parse(expr.expr)) : undefined
    if (literal !== undefined) return expr.reactive && expr.slotId ? `<!--bf:${expr.slotId}-->${literal}<!--/-->` : literal
    const evalCall = this.register(expr.expr, expr.parsed)
    const value = !this.rcdataDepth && /\bchildren\b/.test(expr.expr)
      ? `<&HTML-AND-JAVASCRIPT(${evalCall.replace('.bf.eval(', '.bf.html(')})>`
      : `<&HTML-AND-JAVASCRIPT(${evalCall.replace('.bf.eval(', '.bf.text(')})>`
    return (expr.reactive || this.reactiveLoopDepth > 0 || this.slotRows.size > 0) && expr.slotId ? `<!--bf:${expr.slotId}-->${value}<!--/-->` : value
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
    if (loop.flatMapCallback) throw new Error('Cro adapter: complex flatMap callbacks are not supported yet')
    if (loop.preamble || loop.paramBindings?.length || loop.objectIteration || loop.children.some(containsComponentCall)) return this.renderPreambleLoop(loop)
    let source: string
    try { source = this.ref(loop.array) }
    catch { source = `<${this.register(loop.array, loop.arrayParsed)}>` }
    if (loop.iterationShape === 'keys') source = `<${this.register(loop.array, loop.arrayParsed).replace('.bf.eval(', '.bf.keys(')}>`
    if (loop.sortComparator) {
      const id = `s${Object.keys(this.manifest.sorts).length}`
      const array = loop.arrayParsed ?? parseExpression(loop.array)
      if (array.kind === 'unsupported') throw new Error(`Cro adapter: unsupported sorted array ${loop.array}`)
      this.manifest.sorts[id] = { array, comparator: loop.sortComparator.arrow, rows: [...this.rows] }
      source = `<.bf.sorted('${id}'${this.rows.map(row => `, ${this.rowArg(row)}`).join('')})>`
    }
    const outerRows = [...this.rows]
    const entry = `_bfRow${this.rows.length}`
    const oldParam = this.rowRefs.get(loop.param)
    const oldIndex = loop.index ? this.rowRefs.get(loop.index) : undefined
    const oldSlotParam = this.slotRows.delete(loop.param)
    const oldSlotIndex = loop.index ? this.slotRows.delete(loop.index) : false
    if (loop.index) {
      source = loop.sortComparator
        ? source.replace('.bf.sorted(', '.bf.indexedSorted(')
        : `<${this.register(loop.array, loop.arrayParsed).replace('.bf.eval(', '.bf.indexed(')}>`
      this.rowRefs.set(loop.param, `${entry}.value`)
      this.rowRefs.set(loop.index, `${entry}.index`)
      this.rows.push(loop.param, loop.index)
    } else {
      this.rowRefs.delete(loop.param)
      this.rows.push(loop.param)
    }
    this.reactiveLoopDepth++
    let body = this.renderChildren(loop.children)
    this.reactiveLoopDepth--
    if (loop.filterPredicate) {
      const id = `e${Object.keys(this.manifest.expressions).length}`
      this.manifest.expressions[id] = { ast: loop.filterPredicate.predicate ?? parseExpression(loop.filterPredicate.raw), rows: [...outerRows, loop.filterPredicate.param] }
      const args = [...outerRows.map(row => this.rowArg(row)), `$${loop.index ? `${entry}.value` : loop.param}`]
      body = `<?{ .bf.eval('${id}'${args.map(arg => `, ${arg}`).join('')}) }>${body}</?>`
    }
    this.rows.splice(loop.index ? -2 : -1)
    if (oldSlotParam) this.slotRows.add(loop.param)
    if (loop.index && oldSlotIndex) this.slotRows.add(loop.index)
    if (oldParam) this.rowRefs.set(loop.param, oldParam); else this.rowRefs.delete(loop.param)
    if (loop.index) {
      if (oldIndex) this.rowRefs.set(loop.index, oldIndex); else this.rowRefs.delete(loop.index)
    }
    return `<!--bf-loop:${loop.markerId}--><@${source.slice(1, -1)} : $${loop.index ? entry : loop.param}>${body}</@><!--bf-/loop:${loop.markerId}-->`
  }

  private renderPreambleLoop(loop: IRLoop): string {
    const declarations = loop.preamble?.declarations ?? []
    if (loop.preamble && !loop.preamble.declarations) throw new Error('Cro adapter: loop preamble cannot be reduced to value declarations')
    const bindings = loop.paramBindings ?? []
    if (bindings.some(binding => !binding.segments)) throw new Error('Cro adapter: loop destructure requires structured binding paths')
    const array = loop.arrayParsed ?? parseExpression(loop.array)
    if (array.kind === 'unsupported') throw new Error(`Cro adapter: unsupported loop array ${loop.array}`)
    const id = `p${Object.keys(this.manifest.preambles).length}`
    const outerRows = [...this.rows]
    const filter = loop.filterPredicate && { param: loop.filterPredicate.param, predicate: loop.filterPredicate.predicate ?? parseExpression(loop.filterPredicate.raw) }
    this.manifest.preambles[id] = { array, rows: outerRows, param: loop.param, index: loop.index, bindings, declarations, ...(filter ? { filter } : {}), ...(loop.sortComparator ? { sort: loop.sortComparator.arrow } : {}), chainOrder: loop.chainOrder, iterationShape: loop.iterationShape, objectIteration: loop.objectIteration }
    const entry = `_bfRow${this.rows.length}`
    const names = [...(bindings.length ? bindings.map(b => b.name) : [loop.param]), ...(loop.index ? [loop.index] : []), ...declarations.map(d => d.name)]
    const frame = `${ROW_FRAME}${id}`
    names.push(frame)
    const oldRefs = new Map(names.map(name => [name, this.rowRefs.get(name)]))
    const oldSlots = new Set(this.slotRows)
    for (const name of names) this.slotRows.delete(name)
    if (!bindings.length) this.rowRefs.set(loop.param, `${entry}.value`)
    this.rowRefs.set(frame, entry)
    for (const binding of bindings) this.rowRefs.set(binding.name, `${entry}.locals.${binding.name}`)
    if (loop.index) this.rowRefs.set(loop.index, `${entry}.index`)
    for (const declaration of declarations) this.rowRefs.set(declaration.name, `${entry}.locals.${declaration.name}`)
    this.rows.push(...names)
    this.reactiveLoopDepth++
    const body = this.renderChildren(loop.children)
    this.reactiveLoopDepth--
    this.rows.splice(-names.length)
    this.slotRows = oldSlots
    for (const [name, ref] of oldRefs) {
      if (ref === undefined) this.rowRefs.delete(name)
      else this.rowRefs.set(name, ref)
    }
    const args = outerRows.map(row => `, ${this.rowArg(row)}`).join('')
    return `<!--bf-loop:${loop.markerId}--><@.bf.preambleRows('${id}'${args}) : $${entry}>${body}</@><!--bf-/loop:${loop.markerId}-->`
  }

  // Detached templates receive logical row names as context fields. The
  // enclosing template's loop entry variables exist only at the call site.
  private withScopeComment(node: Extract<IRNode, { type: 'fragment' | 'component' }>, body: string): string {
    return node.needsScopeComment ? `<&HTML-AND-JAVASCRIPT(.bf.scopeComment)>${body}<!--bf-/scope:<.bfScope>-->` : body
  }

  private renderMarkup(nodes: IRNode[]): string {
    const previous = this.slotRows
    this.slotRows = new Set(this.rows)
    try {
      return this.renderChildren(nodes)
    } finally {
      this.slotRows = previous
    }
  }

  renderComponent(comp: IRComponent): string {
    const props = comp.props.filter(p => !p.clientOnly && !/^on[A-Z]/.test(p.name)).map(p => {
      if (p.value.kind === 'literal') return { name: p.name, value: p.value.value }
      if (p.value.kind === 'boolean-shorthand') return { name: p.name, value: true }
      if (p.value.kind === 'expression') return this.seed(p.name, p.value.expr, p.value.parsed)
      if (p.value.kind === 'spread') return this.seed('...', p.value.expr, p.value.parsed)
      if (p.value.kind === 'jsx-children') return { name: p.name, markup: this.renderMarkup(p.value.children) }
      throw new Error(`Cro adapter: unsupported ${p.value.kind} child prop`)
    })
    const id = `c${Object.keys(this.manifest.children).length}`
    const args = this.rows.map(row => this.rowArg(row))
    const spec: Child = { name: comp.name, slotId: comp.slotId, props, rows: [...this.rows], ...(comp.rowPath ? { rowPath: comp.rowPath, rowFrames: this.rows.filter(row => row.startsWith(ROW_FRAME)) } : {}), deriveScope: derivesScopeFromSlot(comp) }
    this.manifest.children[id] = spec
    if (comp.children.length) spec.children = this.renderMarkup(comp.children)
    return `<&HTML-AND-JAVASCRIPT(.bf.child('${id}'${args.map(arg => `, ${arg}`).join('')}))>`
  }
  renderScopeMarker(_instanceIdExpr: string): string { return 'bf-s="<.bfScope>" <&HTML-AND-JAVASCRIPT(.bf.rootAttrs)>' }
  renderSlotMarker(slotId: string): string { return `bf="${slotId}"` }
  renderCondMarker(condId: string): string { return `bf-c="${condId}"` }
}
