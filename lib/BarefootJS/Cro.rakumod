unit module BarefootJS::Cro;

use Cro::WebApp::Template;
use JSON::Fast;

sub render-barefoot(Str:D $template, %props, %manifest --> Str) is export {
    my %data = %props;
    for %manifest<defaults>.list -> %seed {
        %data{%seed<name>} = %seed<value> unless %data{%seed<name>}:exists;
    }
    for %manifest<signals>.list -> %seed {
        %data{%seed<name>} = %seed<from>:exists ?? %data{%seed<from>} !! %seed<value>;
    }
    %data<bfScope> = %manifest<component> ~ '_' ~ (1..12).map({ ('a'..'z', 0..9).flat.pick }).join;
    %data<bfProps> = to-json(%props);
    render-template $template, %data;
}
