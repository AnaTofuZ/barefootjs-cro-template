use lib 'lib';
use Test;
use JSON::Fast;
use BarefootJS::Cro::ScopeId;

my $path = @*ARGS[0] // die 'Usage: raku test/scope-id.raku <scope-ids.json>';
my %vectors = from-json $path.IO.slurp;
sub position(%raw) {
    my %pos = %raw;
    if %pos<kind> eq 'child' {
        %pos<row> = rowPath('', |%raw<rowKeys>);
    } else {
        %pos<path> = rowPath('', |%raw<pathOrdinals>);
    }
    %pos;
}

for %vectors<hash>.list -> %case {
    is fnv1a32(%case<text>), %case<expect>, %case<note>;
}
for %vectors<ids>.list -> %case {
    my %pos = position(%case<position>);
    my $field = %pos<kind> eq 'child' ?? 'row' !! 'path';
    is %pos{$field}, %case<position>{$field}, "%case<note> - encoded path";
    is scopeTag(%pos), %pos<tag>, "%case<note> - tags";
    is scopeIdInput(%case<name>, %pos, %case<k>), %case<input>, "%case<note> - hash input";
    is scopeId(%case<name>, %pos, %case<k>), %case<expect>, "%case<note> - id";
}
for <mint domains> -> $section {
    for %vectors{$section}.list -> %case {
        my %domains;
        my @ids;
        for %case<mints>.list -> %mint {
            my %pos = position(%mint<position>);
            my $domain = asyncTag(%pos<async> // []);
            %domains{$domain} //= {};
            @ids.push(mintScopeId(%domains{$domain}, %mint<name>, %pos));
        }
        is-deeply @ids.Array, %case<expect>, %case<note>;
    }
}
done-testing;
