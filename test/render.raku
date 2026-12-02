use lib 'lib';
use Test;
use JSON::Fast;
use BarefootJS::Cro;
use Cro::WebApp::Template;

my %manifest = from-json 'examples/generated/Counter.json'.IO.slurp;
my $html = render-barefoot 'examples/generated/Counter.crotmp', { initial => 3 }, %manifest;
like $html, / '<!--bf:s0-->3<!--/-->' /, 'signal starts from prop';
like $html, / 'bf-r bf-p=' /, 'root hydration props are present';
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
done-testing;
