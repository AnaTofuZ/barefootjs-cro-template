unit module BarefootJS::Cro;

use Cro::WebApp::Template;
use JSON::Fast;
use BarefootJS::Cro::Expr;

sub render-barefoot(Str:D $template, %props, %manifest --> Str) is export {
    my $model = BarefootJS::Cro::Expr.new(data => %props, expressions => (%manifest<expressions> // {}));
    for %manifest<defaults>.list -> %seed {
        next if $model.values{%seed<name>}:exists;
        $model.set(%seed<name>, %seed<expr>:exists ?? $model.evaluate(%seed<expr>) !! %seed<value>);
    }
    for %manifest<signals>.list -> %seed {
        my $value = (%seed<from>:exists)
            ?? $model.values{%seed<from>}
            !! ((%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.set(%seed<name>, $value);
    }
    my %data = $model.values;
    %data<bfScope> = %manifest<component> ~ '_' ~ (1..12).map({ ('a'..'z', 0..9).flat.pick }).join;
    %data<bfProps> = to-json(%props);
    %data<bf> = $model;
    render-template $template, %data;
}
