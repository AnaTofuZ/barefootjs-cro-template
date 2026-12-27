use lib 'lib';
use BarefootJS::Cro;
use Cro::HTTP::Router;
use Cro::HTTP::Server;
use JSON::Fast;

# Test server for e2e/server-page.spec.ts: a server component renders a client component.
my $dir = 'e2e/server-page/generated';
my $examples = 'examples/generated';
my %counter = from-json "$examples/Counter.json".IO.slurp;
my %page = from-json "$dir/Page.json".IO.slurp;
my %registry = Counter => { template => "$examples/Counter.crotmp", manifest => %counter };
my $app = route {
    get -> 'page' {
        content 'text/html', render-barefoot "$dir/Page.crotmp",
            { initial => 7, secret => 'server-only-test-value' }, %page, :%registry;
    }
    get -> 'Counter.client.js' {
        content 'text/javascript', "$examples/public/Counter.client.js".IO.slurp;
    }
};
my $server = Cro::HTTP::Server.new(:host<0.0.0.0>, :port(3000), :application($app));
$server.start;
react whenever signal(SIGINT) { $server.stop; done; }
