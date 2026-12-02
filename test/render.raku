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
done-testing;
