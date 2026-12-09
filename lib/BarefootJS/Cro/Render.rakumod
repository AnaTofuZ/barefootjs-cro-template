unit module BarefootJS::Cro::Render;

use BarefootJS::Cro::ScopeId;

use Cro::WebApp::Template;
use JSON::Fast;
use BarefootJS::Cro::Expr;

sub render-instance(Str:D $template, %props, %manifest, %used, :$position = { kind => 'root', unit => { kind => 'document' }, path => '' }, :%registry = {}, :%contexts = {}, :%htmlProps = {}, :$parentScope, :$mountSlot, :$instanceId, :$isChild = False, :$fromServer = False, :$linked = False, :$deriveScope = True, :$childrenHtml --> Str) is export {
    my $client = %manifest<isClientComponent> // True;
    my $island = $client && $fromServer;
    my $root = $client && (!$isChild || $island);
    my $adopts = !$island && $position<kind> eq 'child' && (!$client || $deriveScope) && $mountSlot.defined;
    my $scope = $adopts ?? $position<parent> !! ($instanceId // mintScopeId(%used, %manifest<component>, $position));
    my $prefix = $adopts ?? $position<row> !! '';
    my &renderChild = -> $spec, $childProps, $parent, $childrenHtml, $childHtmlProps, @keys {
        my $slot = $spec<slotId>;
        my %position = kind => 'child', unit => $position<unit>,
            parent => ($slot.defined ?? $scope ~ '_' ~ $slot !! $scope), row => rowPath($prefix, |@keys);
        my $entry = %registry{$spec<name>} // die "Missing child component {$spec<name>}";
        render-instance($entry<template>, $childProps, $entry<manifest>, %used, :%position, :%registry, contexts => $parent.contextValues, htmlProps => $childHtmlProps,
            :parentScope($parent.scope), :mountSlot($spec<slotId>), :isChild(True), fromServer => !$client, linked => ($client || $linked), deriveScope => $spec<deriveScope>, :$childrenHtml);
    };
    for (%manifest<propAliases> // {}).kv -> $local, $source {
        %htmlProps{$local} = True if %htmlProps{$source}:exists;
    }
    for (%manifest<restProps> // []).list -> %rest {
        for %htmlProps.keys -> $name {
            %htmlProps{%rest<name> ~ '.' ~ $name} = True unless $name eq any(%rest<exclude>.list);
        }
    }
    my $json = '';
    if $root {
        my %payload = %props;
        if $island {
            %payload<key>:delete;
            %payload = island-props(%payload);
        }
        $json = to-json(%payload, :sorted-keys) if %payload || $island;
    }
    my $model = BarefootJS::Cro::Expr.new(
        data => %props, expressions => (%manifest<expressions> // {}), attributes => (%manifest<attributes> // {}), rawTexts => (%manifest<rawTexts> // {}), sorts => (%manifest<sorts> // {}), preambles => (%manifest<preambles> // {}), providers => (%manifest<providers> // {}), contexts => %contexts, contextDefaults => (%manifest<contextDefaults> // {}),
        children => (%manifest<children> // {}), htmlProps => %htmlProps, propsObjectName => (%manifest<propsObjectName> // ''), childRenderer => &renderChild,
        :$scope, :$parentScope, :$mountSlot, :$isChild, :$root, hostLink => ($linked && !$island && $mountSlot.defined), :$childrenHtml, propsJson => $json);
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
    for (%manifest<defaults> // []).list -> %seed {
        next if $model.values{%seed<name>}:exists;
        $model.set(%seed<name>, %seed<expr>:exists ?? $model.evaluate(%seed<expr>) !! %seed<value>);
        $model.inheritHtmlProp(%seed);
    }
    for |(%manifest<locals> // []), |(%manifest<signals> // []) -> %seed {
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
    %data<bfProps> = $json;
    %data<bf> = $model;
    render-template $template, %data;
}
