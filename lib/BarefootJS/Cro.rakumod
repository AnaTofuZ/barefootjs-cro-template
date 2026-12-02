unit module BarefootJS::Cro;

use Cro::WebApp::Template;
use JSON::Fast;
use BarefootJS::Cro::Expr;

sub render-barefoot(Str:D $template, %props, %manifest, :%registry = {}, :$parentScope, :$mountSlot, :$instanceId, :$isChild = False, :$childrenHtml --> Str) is export {
    my $scope = $isChild && $parentScope.defined && $mountSlot.defined
        ?? $parentScope ~ '_' ~ $mountSlot
        !! ($instanceId // %manifest<component> ~ '_' ~ (1..12).map({ ('a'..'z', 0..9).flat.pick }).join);
    my &renderChild = -> $spec, $childProps, $parent {
        my $entry = %registry{$spec<name>} // die "Missing child component {$spec<name>}";
        render-barefoot($entry<template>, $childProps, $entry<manifest>, :%registry,
            :parentScope($parent.scope), :mountSlot($spec<slotId>), :isChild(True), childrenHtml => $spec<children>);
    };
    my $model = BarefootJS::Cro::Expr.new(
        data => %props, expressions => (%manifest<expressions> // {}),
        children => (%manifest<children> // {}), childRenderer => &renderChild,
        :$scope, :$parentScope, :$mountSlot, :$isChild, :$childrenHtml, propsJson => to-json(%props));
    if %manifest<propsObjectName> {
        $model.set(%manifest<propsObjectName>, %props);
    }
    for (%manifest<propAliases> // {}).kv -> $local, $source {
        $model.set($local, %props{$source}) if %props{$source}:exists;
    }
    for %manifest<defaults>.list -> %seed {
        next if $model.values{%seed<name>}:exists;
        $model.set(%seed<name>, %seed<expr>:exists ?? $model.evaluate(%seed<expr>) !! %seed<value>);
    }
    for (%manifest<locals> // []).list -> %seed {
        my $value = (%seed<from>:exists)
            ?? $model.values{%seed<from>}
            !! ((%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.set(%seed<name>, $value);
    }
    for %manifest<signals>.list -> %seed {
        my $value = (%seed<from>:exists)
            ?? $model.values{%seed<from>}
            !! ((%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.set(%seed<name>, $value);
    }
    for (%manifest<memos> // []).list -> %seed {
        $model.set(%seed<name>, (%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
    }
    my %data = $model.values;
    %data<bfScope> = $scope;
    %data<bfProps> = to-json(%props);
    %data<bf> = $model;
    render-template $template, %data;
}
