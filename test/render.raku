use lib 'lib';
use Test;
use JSON::Fast;
use BarefootJS::Cro;
use BarefootJS::Cro::Expr;
use BarefootJS::Cro::ScopeId;
use Cro::WebApp::Template;

my %manifest = from-json 'examples/generated/Counter.json'.IO.slurp;
my $html = render-barefoot 'examples/generated/Counter.crotmp', { initial => 3 }, %manifest;
like $html, / '<!--bf:s0-->3<!--/-->' /, 'signal starts from prop';
like $html, / 'bf-r="" bf-p=' /, 'root hydration props are present';
like $html, / 'src="/Counter.client.js"' /, 'client script is registered';
like render-barefoot('examples/generated/Counter.crotmp', {}, %manifest), / '<!--bf:s0-->0<!--/-->' /, 'default applies';
like render-barefoot('examples/generated/Counter.crotmp', { initial => '<script>' }, %manifest), / '<!--bf:s0-->&lt;script&gt;<!--/-->' /, 'Cro escapes prop text';
spurt '/tmp/barefoot-list.crotmp', '<@.items : $item><li data-key="<$item>"><$item></li></@>';
is render-template('/tmp/barefoot-list.crotmp', { items => ['one', 'two'] }), '<li data-key="one">one</li><li data-key="two">two</li>', 'Cro iteration syntax renders rows';
spurt '/tmp/barefoot-choice.crotmp', '<?.ready>yes</?><!>no</!>';
is render-template('/tmp/barefoot-choice.crotmp', { ready => True }), 'yes', 'Cro true branch renders';
is render-template('/tmp/barefoot-choice.crotmp', { ready => False }), 'no', 'Cro false branch renders';
class ChildProbe { method markup($name) { "<em>{$name}</em>" } }
spurt '/tmp/barefoot-method.crotmp', '<&HTML-AND-JAVASCRIPT(.markup(' ~ "'hi'" ~ '))>';
is render-template('/tmp/barefoot-method.crotmp', ChildProbe.new), '<em>hi</em>', 'Cro can call a Raku model method for child markup';
class EvalProbe { method value($id) { $id eq 'n' ?? 3 !! Nil }; method rows($id) { ['x', 'y'] } }
spurt '/tmp/barefoot-eval.crotmp', '<.value(' ~ "'n'" ~ ')><@.rows(' ~ "'r'" ~ ') : $x><$x></@>';
is render-template('/tmp/barefoot-eval.crotmp', EvalProbe.new), '3xy', 'Cro can invoke model methods in expressions and loops';
class ExprProbe { method eval($id, $row?) { $id eq 'items' ?? ['a', 'b'] !! $id eq 'yes' ?? True !! $row.uc } }
spurt '/tmp/barefoot-expr.crotmp', q:to/TEMPLATE/;
<?{ .bf.eval('yes') }><@.bf.eval('items') : $row><.bf.eval('row', $row)></@></?>
TEMPLATE
is render-template('/tmp/barefoot-expr.crotmp', { bf => ExprProbe.new }).trim, 'AB', 'Cro can evaluate scoped expressions through Raku';
my $evaluator = BarefootJS::Cro::Expr.new(data => { n => 3 }, expressions => {
    e0 => { ast => { kind => 'binary', op => '+', left => { kind => 'identifier', name => 'n' }, right => { kind => 'literal', value => 1 } }, rows => [] },
});
is $evaluator.eval('e0'), 4, 'Raku evaluates compiler arithmetic AST';
my $attr-evaluator = BarefootJS::Cro::Expr.new(
    data => { bag => { q[x" onmouseover="evil] => 'bad', safe => '<x>' } },
    attributes => { a0 => { rows => [], entries => [$( { name => '...', value => { kind => 'spread', parsed => { kind => 'identifier', name => 'bag' } } } )] } },
);
is $attr-evaluator.attrs('a0'), 'safe="&lt;x&gt;"', 'spread attributes reject invalid names and escape values';
is-deeply $evaluator.evaluate({ kind => 'array-literal', elements => [{ kind => 'literal', value => 1 }, { kind => 'literal', value => 2 }] }), [1, 2], 'Raku evaluates array seed';
my %derived = from-json 'examples/generated/Derived.json'.IO.slurp;
like render-barefoot('examples/generated/Derived.crotmp', {}, %derived), / '<!--bf:s0-->8<!--/-->' /, 'derived signal and expression render through Cro';
is $evaluator.evaluate({ kind => 'template-literal', parts => [
    { type => 'string', value => 'Hello ' },
    { type => 'expression', expr => { kind => 'identifier', name => 'n' } },
] }), 'Hello 3', 'Raku evaluates template literal';
my $indexed-arrow = { kind => 'arrow', params => ['item', 'index'], body => { kind => 'identifier', name => 'index' } };
my $items-ast = { kind => 'array-literal', elements => [$( { kind => 'literal', value => 'a' } ), $( { kind => 'literal', value => 'b' } )] };
is-deeply $evaluator.evaluate({ kind => 'call', callee => { kind => 'member', object => $items-ast, property => 'map' }, args => [$indexed-arrow] }), [0, 1], 'array callback receives its index';
my $empty-ast = { kind => 'array-literal', elements => [] };
for 'some', 'every' -> $method {
    is $evaluator.evaluate({ kind => 'call', callee => { kind => 'member', object => $empty-ast, property => $method }, args => [$indexed-arrow] }), $method eq 'every', "empty array $method result";
}
for 'findIndex', 'findLastIndex' -> $method {
    is $evaluator.evaluate({ kind => 'call', callee => { kind => 'member', object => $empty-ast, property => $method }, args => [$indexed-arrow] }), -1, "empty array $method returns -1";
}
my $slice-ast = { kind => 'array-method', method => 'slice', object => $items-ast, args => [$( { kind => 'literal', value => -1 } )] };
is-deeply $evaluator.evaluate($slice-ast), ['b'], 'negative slice index counts from the end';
is $evaluator.evaluate({ kind => 'array-method', method => 'at', object => $items-ast, args => [$( { kind => 'literal', value => -1 } )] }), 'b', 'negative at index counts from the end';
my @reversible = <a b>;
my $reverse-evaluator = BarefootJS::Cro::Expr.new(data => { items => @reversible });
$reverse-evaluator.evaluate({ kind => 'array-method', method => 'reverse', object => { kind => 'identifier', name => 'items' }, args => [] });
is-deeply $reverse-evaluator.values<items>, ['b', 'a'], 'reverse mutates its source array';
my $preamble-evaluator = BarefootJS::Cro::Expr.new(
    data => from-json('{"items":[{"keep":true,"label":"ok"},{"keep":false}]}'),
    preambles => from-json('{"p0":{"array":{"kind":"identifier","name":"items"},"rows":[],"param":"item","index":null,"bindings":[],"filter":{"param":"row","predicate":{"kind":"member","object":{"kind":"identifier","name":"row"},"property":"keep"}},"declarations":[{"name":"base","valueParsed":{"kind":"member","object":{"kind":"identifier","name":"item"},"property":"label"}},{"name":"text","valueParsed":{"kind":"binary","op":"+","left":{"kind":"identifier","name":"base"},"right":{"kind":"literal","value":"!"}}}]}}'),
);
my @preamble-rows = $preamble-evaluator.preambleRows('p0');
is @preamble-rows.elems, 1, 'preamble only runs for filtered rows';
is @preamble-rows[0]<locals><text>, 'ok!', 'preamble declarations read earlier locals';
my $string-evaluator = BarefootJS::Cro::Expr.new(data => { value => 'a,b,c' });
is-deeply $string-evaluator.evaluate(from-json('{"kind":"array-method","method":"split","object":{"kind":"identifier","name":"value"},"args":[{"kind":"literal","value":","},{"kind":"literal","value":2}]}')), ['a', 'b'], 'string split honors its limit';
is $string-evaluator.evaluate(from-json('{"kind":"array-method","method":"startsWith","object":{"kind":"identifier","name":"value"},"args":[{"kind":"literal","value":"b"},{"kind":"literal","value":2}]}')), True, 'startsWith honors its position';
my $context-evaluator = BarefootJS::Cro::Expr.new(
    data => {},
    contextDefaults => from-json('{"Theme":{"kind":"literal","value":"light"}}'),
    expressions => from-json('{"e0":{"rows":[],"ast":{"kind":"call","callee":{"kind":"identifier","name":"useContext"},"args":[{"kind":"identifier","name":"Theme"}]}}}'),
    providers => from-json(q|{"v0":{"contextName":"Theme","value":{"kind":"literal","value":"dark"},"rows":[],"children":"<.bf.eval('e0')><&HTML-AND-JAVASCRIPT(.bf.provider('v1'))><.bf.eval('e0')>"},"v1":{"contextName":"Theme","value":{"kind":"literal","value":"blue"},"rows":[],"children":"<.bf.eval('e0')>"}}|),
);
is $context-evaluator.eval('e0'), 'light', 'context default is available outside providers';
is $context-evaluator.provider('v0'), 'darkbluedark', 'nested provider restores its parent value';
is $context-evaluator.eval('e0'), 'light', 'provider restores the default after rendering';
is-deeply $evaluator.flattenValues([1, [2, [3]]], 2), [1, 2, 3], 'flat respects nested depth';
is $evaluator.evaluate(from-json('{"kind":"call","callee":{"kind":"member","object":{"kind":"array-literal","elements":[]},"property":"reduce"},"args":[{"kind":"arrow","params":["a","b"],"body":{"kind":"binary","op":"+","left":{"kind":"identifier","name":"a"},"right":{"kind":"identifier","name":"b"}}},{"kind":"literal","value":7}]}')), 7, 'reduce returns the seed for an empty array';
my $object-iterator = BarefootJS::Cro::Expr.new(
    data => { counts => { banana => 5, apple => 3 } },
    preambles => from-json('{"p0":{"array":{"kind":"identifier","name":"counts"},"rows":[],"param":"value","index":"key","bindings":[],"declarations":[],"objectIteration":"entries"}}'),
);
is-deeply $object-iterator.preambleRows('p0').map({ [$_<index>, $_<value>] }).Array, [['apple', 3], ['banana', 5]], 'object entries use sorted string keys';
my %list = from-json 'examples/generated/List.json'.IO.slurp;
like render-barefoot('examples/generated/List.crotmp', from-json('{"items":[{"id":"a","price":5}]}'), %list), / '<li data-key="a"><!--bf:s0-->10<!--/--></li>' /, 'row expression reads scoped data';
my %nested = from-json 'examples/generated/Nested.json'.IO.slurp;
my %registry = Child => { template => 'examples/generated/Child.crotmp', manifest => %nested<Child> };
my $parent = render-barefoot('examples/generated/Parent.crotmp', { name => 'Ada' }, %nested<Parent>, :%registry);
my %document-root = kind => 'root', unit => { kind => 'document' }, path => '';
my $parent-slot = scopeId('Parent', %document-root) ~ '_s0';
like $parent, / '<span' .* 'bf-s="' $parent-slot '"' .* '>Ada' /, 'server child inherits its slot scope and renders the passed prop';
unlike $parent, / 'bf-h=' | 'bf-m=' /, 'a server tree without a client ancestor has no host links';
spurt '/tmp/barefoot-children.crotmp', '<section><&HTML-AND-JAVASCRIPT(.bf.childrenHtml)></section>';
my %child-manifest = component => 'Card', propsObjectName => 'props', propAliases => {}, defaults => [], locals => [], signals => [], memos => [], expressions => {}, children => {};
is render-barefoot('/tmp/barefoot-children.crotmp', { children => '<script>alert(1)</script>' }, %child-manifest), '<section>&lt;script&gt;alert(1)&lt;/script&gt;</section>', 'external children text is escaped';
my $jsx-prop-evaluator = BarefootJS::Cro::Expr.new(
    data => { props => { header => '<strong>safe</strong>' } },
    propsObjectName => 'props', htmlProps => { header => True },
    expressions => { e0 => { ast => { kind => 'member', object => { kind => 'identifier', name => 'props' }, property => 'header' }, rows => [] } },
);
is $jsx-prop-evaluator.text('e0'), '<strong>safe</strong>', 'compiler-rendered JSX prop is inserted as markup';
my $plain-prop-evaluator = BarefootJS::Cro::Expr.new(
    data => { props => { header => '<script>bad</script>' } },
    propsObjectName => 'props', htmlProps => {},
    expressions => { e0 => { ast => { kind => 'member', object => { kind => 'identifier', name => 'props' }, property => 'header' }, rows => [] } },
);
is $plain-prop-evaluator.text('e0'), '&lt;script&gt;bad&lt;/script&gt;', 'ordinary prop remains escaped';
is $plain-prop-evaluator.renderMarkup('<i><$x>/<.x></i>', { x => '<unsafe>' }), '<i>&lt;unsafe&gt;/&lt;unsafe&gt;</i>', 'standalone JSX prop markup exposes both row bindings and context';
spurt '/tmp/barefoot-attr-conditional.crotmp', '<div class="<?.ready>on</?><!>off</!>"></div>';
is render-template('/tmp/barefoot-attr-conditional.crotmp', { ready => True }), '<div class="on"></div>', 'Cro conditional works inside an attribute';
like $html, / 'bf-s="Counter_qn5phd"' /, 'first Counter uses its document root position';
is render-barefoot('examples/generated/Counter.crotmp', { initial => 3 }, %manifest),
    $html, 'each render starts a fresh session';

my $dir = $*TMPDIR.add("cro-scope-test-{$*PID}");
$dir.mkdir;
LEAVE { if $dir.defined && $dir.d { .unlink for $dir.dir; $dir.rmdir } }
my $root = $dir.add('Scope-counter.crotmp');
my $leaf = $dir.add('Leaf.crotmp');
my $wrapper = $dir.add('Wrapper.crotmp');
spurt $leaf, '<.bfScope>|';
spurt $wrapper, q[<&HTML-AND-JAVASCRIPT(.bf.child('leaf'))>];
spurt $root, q[<@.frames : $frame><&HTML-AND-JAVASCRIPT(.bf.child('wrapper', $frame))></@><&HTML-AND-JAVASCRIPT(.bf.child('other'))>];
my %root-manifest = component => 'Counter', children => from-json(q|{
    "wrapper":{"name":"Wrapper","slotId":"s0","deriveScope":true,"rows":["frame"],"props":[],
        "rowFrames":["frame"],"rowPath":[{"key":"item","keyParsed":{"kind":"identifier","name":"item"},"index":null}]},
    "other":{"name":"Leaf","slotId":"s1","deriveScope":false,"rows":[],"props":[]}
}|);
my %tree = Wrapper => { template => $wrapper.Str, manifest => {
    component => 'Wrapper', children => { leaf => {
        name => 'Leaf', slotId => 's2', deriveScope => False, rows => [], props => []
    } }
} }, Leaf => { template => $leaf.Str, manifest => { component => 'Leaf' } };
my @keys = <a b a>;
my @frames = @keys.map(-> $item { { scope => { item => $item } } });
my @ids = render-barefoot($root.Str, { frames => @frames }, %root-manifest, registry => %tree).split('|', :skip-empty);
is @ids.unique.elems, 4, 'distinct slots, rows and duplicate keys all mint unique ids';
my %position = kind => 'child', unit => { kind => 'document' }, parent => 'Counter_qn5phd_s0_s2';
for @keys.kv -> $index, $key {
    %position<row> = rowPath('', $key);
    is @ids[$index], scopeId('Leaf', %position, $index == 2 ?? 1 !! 0),
        "adopting wrapper preserves row $index and duplicate occurrence";
}
%position<parent> = 'Counter_qn5phd_s1';
%position<row> = '';
is @ids[3], scopeId('Leaf', %position), 'another slot has its own position';

my $host-template = $dir.add('Host.crotmp');
my $section-template = $dir.add('Linked-section.crotmp');
my $aside-template = $dir.add('Boundary-aside.crotmp');
my $markers = 'bf-s="<.bfScope>" <&HTML-AND-JAVASCRIPT(.bf.rootAttrs)>';
my $call = q[<&HTML-AND-JAVASCRIPT(.bf.child('next'))>];
spurt $host-template, '<main ' ~ $markers ~ '>' ~ $call ~ '</main>';
spurt $section-template, '<section ' ~ $markers ~ '>' ~ $call ~ '</section>';
spurt $aside-template, '<aside ' ~ $markers ~ '><&HTML-AND-JAVASCRIPT(.bf.childrenHtml)></aside>';

my %host = component => 'Host', isClientComponent => False, children => from-json(q|{
    "next":{"name":"Panel","slotId":"s0","deriveScope":true,"rows":[],"props":[
        {"name":"label","from":"title"},{"name":"heading","markup":"<b>Title</b>"}
    ],"children":"<i>Body</i>"}
}|);
my %panel = component => 'Panel', isClientComponent => True, children => from-json(q|{
    "next":{"name":"Leaf","slotId":"s1","deriveScope":true,"rows":[],"props":[]}
}|);
my %boundary = Panel => { template => $aside-template.Str, manifest => %panel },
    Leaf => { template => $aside-template.Str, manifest => { component => 'Leaf', isClientComponent => False } };
my %inputs = title => 'public-title', secret => 'private-test-value';
my $host-id = scopeId('Host', %document-root);
my $slot = $host-id ~ '_s0';
my $panel-id = scopeId('Panel', { kind => 'child', unit => %document-root<unit>, parent => $slot, row => '' });
my $server = render-barefoot($aside-template.Str, %inputs, %host);
like $server, / 'bf-s="' $host-id '"' /, 'server root keeps its scope';
unlike $server, / 'bf-r=' | 'bf-p=' | 'public-title' | 'private-test-value' /, 'server root serializes none of its input';

my $island = render-barefoot($host-template.Str, %inputs, %host, registry => %boundary);
my $payload = to-json({ label => 'public-title' }, :sorted-keys).subst('"', '&quot;', :g);
like $island, / '<aside bf-s="' $panel-id '" bf-r="" bf-p="' $payload '">' /,
    'client child mints at the server slot and serializes only its evaluated data';
like $island, / '<i>Body</i>' /, 'JSX children still render on the server';
unlike $island, / 'bf-h=' | 'bf-m=' | 'private-test-value' /, 'independent client root has no host link or private input';

%host<isClientComponent> = True;
my $hosted = render-barefoot($host-template.Str, %inputs, %host, registry => %boundary);
like $hosted, / '<aside bf-s="' $slot '" bf-h="' $host-id '" bf-m="s0">' /,
    'hosted client child adopts its slot with a host link and no root payload';

%panel<isClientComponent> = False;
%boundary<Panel><template> = $section-template.Str;
my $linked = render-barefoot($host-template.Str, %inputs, %host, registry => %boundary);
like $linked, / '<section bf-s="' $slot '" bf-h="' $host-id '" bf-m="s0">' /,
    'server child of a client links to the client slot';
like $linked, / '<aside bf-s="' $slot '_s1" bf-h="' $slot '" bf-m="s1">' /,
    'server grandchild links to the intermediate server scope';

spurt $dir.add('Counter.crotmp'), q[<div bf-s="<.bfScope>" <&HTML-AND-JAVASCRIPT(.bf.rootAttrs)> <&HTML-AND-JAVASCRIPT(.bf.attrs('bag'))>></div>];
spurt $dir.add('manifests.json'), q|{
    "Counter":{"component":"Counter","attributes":{"bag":{"rows":[],"entries":[
        {"name":"...","value":{"kind":"spread","parsed":{"kind":"identifier","name":"attrs"}}}
    ]}}}
}|;
spurt $dir.add('props.json'), q|{"__instanceId":null,"z":0,"a":1,"attrs":{"title":"ok","id":"probe","lang":"en"}}|;
sub sample-render() {
    my $proc = run $*EXECUTABLE, 'scripts/render-fixture.raku', $dir.Str, 'Counter', :out, :bin;
    my $bytes = $proc.out.slurp(:close);
    is $proc.exitcode, 0, 'fixture process succeeded';
    $bytes;
}
my $sample = sample-render();
is-deeply sample-render(), $sample, 'independent processes render identical bytes';
like $sample.decode, / 'bf-s="Counter_qn5phd"' /, 'null harness pin mints the document root';
like $sample.decode, / 'id="probe" lang="en" title="ok"' /, 'unordered spread keys have stable output order';

my &ident = -> $name { %( kind => 'identifier', :$name ) };
my $absent = BarefootJS::Cro::Expr.new(data => { items => ['a', 'b'], n => 1 });
my &item-at = -> $name, $optional { %( kind => 'index-access', object => ident($name), index => ident('n'), :$optional ) };
is $absent.evaluate(item-at('items', True)), 'b', 'optional indexed access reads a present array';
nok $absent.evaluate(item-at('missing', True)).defined, 'optional indexed access of a missing value is undefined';
dies-ok { $absent.evaluate(item-at('missing', False)) }, 'plain indexed access of a missing value fails';
for { defaults => [{ kind => 'literal', value => 1 },] }, { rest => True }, { callKind => 'async' } -> %extra {
    my %arrow = kind => 'arrow', params => ['x'], body => ident('x'), |%extra;
    throws-like { $absent.invokeArrow(%arrow, ['a']) }, Exception, message => /'Unsupported default, rest, async or generator'/,
        "a callback with {%extra.keys} fails instead of rendering a wrong value";
}

spurt $dir.add('Seeds.crotmp'), q[<&HTML-AND-JAVASCRIPT(.bf.text('a'))>|<&HTML-AND-JAVASCRIPT(.bf.text('b'))>|<&HTML-AND-JAVASCRIPT(.bf.text('c'))>];
my %seeds = component => 'Seeds', defaults => [{ name => 'label', from => 'title' },],
    signals => [{ name => 'current', from => 'label' },], memos => [{ name => 'shown', from => 'title' },],
    expressions => %( <a b c>.kv.map(-> $i, $id { $id => { ast => ident(<label current shown>[$i]), rows => [] } }) );
is render-barefoot($dir.add('Seeds.crotmp').Str, { title => 'T' }, %seeds), 'T|T|T', 'defaults, signals and memos can copy a prop';
is render-barefoot($dir.add('Seeds.crotmp').Str, { title => 'T', label => 'L' }, %seeds), 'L|L|T', 'a passed prop wins over its default';
done-testing;
