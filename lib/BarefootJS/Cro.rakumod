unit module BarefootJS::Cro;

use BarefootJS::Cro::Render;

sub render-barefoot(Str:D $template, %props, %manifest, :%registry = {}, :%contexts = {}, :%htmlProps = {}, :$parentScope, :$mountSlot, :$isChild = False, :$deriveScope = True, :$childrenHtml --> Str) is export {
    render-instance($template, %props, %manifest, {}, :%registry, :%contexts, :%htmlProps,
        :$parentScope, :$mountSlot, :$isChild, :$deriveScope, :$childrenHtml);
}
