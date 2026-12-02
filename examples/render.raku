use lib 'lib';
use BarefootJS::Cro;
use JSON::Fast;

my %manifest = from-json 'examples/generated/Counter.json'.IO.slurp;
say render-barefoot 'examples/generated/Counter.crotmp', { initial => 3 }, %manifest;
