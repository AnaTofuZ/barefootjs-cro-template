use lib 'lib';
use BarefootJS::Cro;
use Cro::HTTP::Router;
use Cro::HTTP::Server;
use JSON::Fast;

my %manifest = from-json 'examples/generated/Counter.json'.IO.slurp;
my $app = route {
    get -> {
        content 'text/html', render-barefoot 'examples/generated/Counter.crotmp', { initial => 3 }, %manifest;
    }
    get -> 'Counter.client.js' {
        content 'text/javascript', 'examples/generated/public/Counter.client.js'.IO.slurp;
    }
};
my $server = Cro::HTTP::Server.new(:host<0.0.0.0>, :port(3000), :application($app));
$server.start;
react whenever signal(SIGINT) { $server.stop; done; }
