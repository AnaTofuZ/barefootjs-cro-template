use lib 'lib';
use JSON::Fast;
use BarefootJS::Cro::Testing;

my $base = @*ARGS[0];
my %manifests = from-json "$base/manifests.json".IO.slurp;
my %props = from-json "$base/props.json".IO.slurp;
my $instance-id = (%props<__instanceId>:exists) ?? %props<__instanceId> !! 'test';
%props<__instanceId>:delete;
my $component = @*ARGS[1];
my %registry;
for %manifests.kv -> $name, $manifest {
    %registry{$name} = { template => "$base/$name.crotmp", manifest => $manifest };
}
print render-fixture("$base/$component.crotmp", %props, %manifests{$component}, :%registry, instanceId => $instance-id);
