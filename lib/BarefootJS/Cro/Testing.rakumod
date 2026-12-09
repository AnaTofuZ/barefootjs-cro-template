unit module BarefootJS::Cro::Testing;

use BarefootJS::Cro::Render;

sub render-fixture($template, %props, %manifest, :%registry, :$instanceId) is export {
    render-instance($template, %props, %manifest, {}, :%registry, :$instanceId);
}
