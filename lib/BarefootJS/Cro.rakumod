unit module BarefootJS::Cro;

use Cro::WebApp::Template;
use JSON::Fast;
use BarefootJS::Cro::Expr;

sub render-barefoot(Str:D $template, %props, %manifest, :%registry = {}, :%contexts = {}, :%htmlProps = {}, :$parentScope, :$mountSlot, :$instanceId, :$isChild = False, :$deriveScope = True, :$childrenHtml --> Str) is export {
    my $scope = $isChild && $deriveScope && $parentScope.defined && $mountSlot.defined
        ?? $parentScope ~ '_' ~ $mountSlot
        !! ($instanceId // %manifest<component> ~ '_' ~ (1..12).map({ ('a'..'z', 0..9).flat.pick }).join);
    my &renderChild = -> $spec, $childProps, $parent, $childrenHtml, $childHtmlProps {
        my $entry = %registry{$spec<name>} // die "Missing child component {$spec<name>}";
        render-barefoot($entry<template>, $childProps, $entry<manifest>, :%registry, contexts => $parent.contextValues, htmlProps => $childHtmlProps,
            :parentScope($parent.scope), :mountSlot($spec<slotId>), :isChild(True), deriveScope => $spec<deriveScope>, :$childrenHtml);
    };
    for (%manifest<propAliases> // {}).kv -> $local, $source {
        %htmlProps{$local} = True if %htmlProps{$source}:exists;
    }
    for (%manifest<restProps> // []).list -> %rest {
        for %htmlProps.keys -> $name {
            %htmlProps{%rest<name> ~ '.' ~ $name} = True unless $name eq any(%rest<exclude>.list);
        }
    }
    my $model = BarefootJS::Cro::Expr.new(
        data => %props, expressions => (%manifest<expressions> // {}), attributes => (%manifest<attributes> // {}), rawTexts => (%manifest<rawTexts> // {}), sorts => (%manifest<sorts> // {}), preambles => (%manifest<preambles> // {}), providers => (%manifest<providers> // {}), contexts => %contexts, contextDefaults => (%manifest<contextDefaults> // {}),
        children => (%manifest<children> // {}), htmlProps => %htmlProps, propsObjectName => (%manifest<propsObjectName> // ''), childRenderer => &renderChild,
        :$scope, :$parentScope, :$mountSlot, :$isChild, :$childrenHtml, propsJson => to-json(%props));
    if %manifest<propsObjectName> {
        $model.set(%manifest<propsObjectName>, %props);
    }
    for (%manifest<propAliases> // {}).kv -> $local, $source {
        $model.set($local, %props{$source}) if %props{$source}:exists;
    }
    for (%manifest<restProps> // []).list -> %rest {
        my %remaining = %props;
        for %rest<exclude>.list -> $name { %remaining{$name}:delete }
        $model.set(%rest<name>, %remaining);
    }
    for %manifest<defaults>.list -> %seed {
        next if $model.values{%seed<name>}:exists;
        $model.set(%seed<name>, %seed<expr>:exists ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.inheritHtmlProp(%seed);
    }
    for (%manifest<locals> // []).list -> %seed {
        my $value = (%seed<from>:exists)
            ?? $model.values{%seed<from>}
            !! ((%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.set(%seed<name>, $value);
        $model.inheritHtmlProp(%seed);
    }
    for %manifest<signals>.list -> %seed {
        my $value = (%seed<from>:exists)
            ?? $model.values{%seed<from>}
            !! ((%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.set(%seed<name>, $value);
        $model.inheritHtmlProp(%seed);
    }
    for (%manifest<memos> // []).list -> %seed {
        $model.set(%seed<name>, (%seed<expr>:exists) ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.inheritHtmlProp(%seed);
    }
    my %data = $model.values;
    %data<bfScope> = $scope;
    %data<bfProps> = to-json(%props);
    %data<bf> = $model;
    render-template $template, %data;
}
