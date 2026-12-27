unit module BarefootJS::Cro::Render;

use BarefootJS::Cro::ScopeId;

use Cro::WebApp::Template;
use JSON::Fast;
use BarefootJS::Cro::Expr;

# Extend the names of props that hold markup to their aliases and rest objects.
sub mark-html-props(%manifest, %htmlProps) {
    for (%manifest<propAliases> // {}).kv -> $local, $source {
        %htmlProps{$local} = True if %htmlProps{$source}:exists;
    }
    for (%manifest<restProps> // []).list -> %rest {
        for %htmlProps.keys -> $name {
            %htmlProps{%rest<name> ~ '.' ~ $name} = True unless $name eq any(%rest<exclude>.list);
        }
    }
}

sub props-json(%props, :$island --> Str) {
    my %payload = %props;
    if $island {
        %payload<key>:delete;
        %payload = island-props(%payload);
    }
    %payload || $island ?? to-json(%payload, :sorted-keys) !! '';
}

sub bind-props($model, %props, %manifest) {
    $model.set(%manifest<propsObjectName>, %props) if %manifest<propsObjectName>;
    for (%manifest<propAliases> // {}).kv -> $local, $source {
        $model.set($local, %props{$source}) if %props{$source}:exists;
    }
    for (%manifest<restProps> // []).list -> %rest {
        my %remaining = %props;
        for %rest<exclude>.list -> $name { %remaining{$name}:delete }
        $model.set(%rest<name>, %remaining);
    }
}

sub seed-value($model, %seed) {
    return $model.values{%seed<from>} if %seed<from>:exists;
    %seed<expr>:exists ?? $model.evaluate(%seed<expr>) !! %seed<value>;
}

# Later seeds can read earlier ones, so the order matters.
sub seed-values($model, %manifest) {
    my @defaults = (%manifest<defaults> // []).grep({ $model.values{$_<name>}:!exists });
    for |@defaults, |<locals signals memos>.map({ |(%manifest{$_} // []) }) -> %seed {
        $model.set(%seed<name>, seed-value($model, %seed));
        $model.inheritHtmlProp(%seed);
    }
}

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
    mark-html-props(%manifest, %htmlProps);
    my $json = $root ?? props-json(%props, :$island) !! '';
    my %parts = <expressions attributes rawTexts sorts preambles providers contextDefaults children>.map({ $_ => %manifest{$_} // {} });
    my $model = BarefootJS::Cro::Expr.new(|%parts,
        data => %props, contexts => %contexts, htmlProps => %htmlProps, propsObjectName => (%manifest<propsObjectName> // ''), childRenderer => &renderChild,
        :$scope, :$parentScope, :$mountSlot, :$isChild, :$root, hostLink => ($linked && !$island && $mountSlot.defined), :$childrenHtml, propsJson => $json);
    bind-props($model, %props, %manifest);
    seed-values($model, %manifest);
    my %data = $model.values;
    %data<bfScope> = $scope;
    %data<bfProps> = $json;
    %data<bf> = $model;
    render-template $template, %data;
}
