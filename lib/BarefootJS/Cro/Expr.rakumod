unit class BarefootJS::Cro::Expr;

use Cro::WebApp::Template::Repository;

# Object expressions retain their source order for subsequent attribute spreads.
class LiteralObject is Hash {
    has @.property-order;

    method put($key, $value) {
        @!property-order.push($key) unless self{$key}:exists;
        self{$key} = $value;
    }
}

sub spread-keys($object) {
    $object ~~ LiteralObject ?? $object.property-order.list !! $object.keys.sort;
}

# Preserve markup identity through spreads, aliases and nested data structures.
role RenderedMarkup { }

sub island-props($value) is export {
    return Any if $value ~~ RenderedMarkup;
    if $value ~~ Associative {
        return $value.pairs.grep({ .value !~~ RenderedMarkup }).map({ .key => island-props(.value) }).Hash;
    }
    return $value.map({ island-props($_) }).Array if $value ~~ Positional;
    $value;
}

has %.data;
has %.expressions;
has %.attributes;
has %.rawTexts;
has %.sorts;
has %.preambles;
has %.providers;
has %.contexts;
has %.contextDefaults;
has %.htmlProps;
has $.propsObjectName;
has %.children;
has &.childRenderer;
has $.scope;
has $.parentScope;
has $.mountSlot;
has $.isChild;
has $.root;
has $.hostLink;
has $.propsJson;
has $.childrenHtml;

method values { %!data }
method contextValues { %!contexts }
method set(Str $name, $value) { %!data{$name} = $value }
method childrenHtml {
    return $!childrenHtml if $!childrenHtml.defined;
    return %!data<children>.Str if %!data<children> ~~ RenderedMarkup;
    return '' unless %!data<children>.defined;
    %!data<children>.Str.trans(['&', '<', '>', '"'] => ['&amp;', '&lt;', '&gt;', '&quot;']);
}

method rootAttrs {
    my @attrs;
    if $!root {
        @attrs.push('bf-r=""');
        @attrs.push('bf-p="' ~ escape-attr($!propsJson) ~ '"') if $!propsJson.chars;
    }
    if $!hostLink {
        @attrs.push('bf-h="' ~ escape-attr($!parentScope) ~ '"', 'bf-m="' ~ escape-attr($!mountSlot) ~ '"');
    }
    @attrs.push('data-key="' ~ escape-attr(%!data<key>) ~ '"') if $!isChild && %!data<key>.defined;
    @attrs.join(' ');
}

method scopeComment {
    my $link = $!hostLink ?? "|h=$!parentScope|m=$!mountSlot" !! '';
    my $props = $!propsJson.chars ?? '|' ~ $!propsJson.trans(['<', '>'] => ['\\u003c', '\\u003e']) !! '';
    '<!--bf-scope:' ~ $!scope ~ $link ~ $props ~ '-->';
}

method child(Str $id, *@rows) {
    my $spec = %!children{$id} // die "Missing child $id";
    my %scope;
    for $spec<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    my %props = self.childProps($spec, %scope);
    my %htmlProps = %props.pairs.grep({ .value ~~ RenderedMarkup }).map({ .key => True });
    my $childrenHtml = %props<children> if %htmlProps<children>:exists;
    &!childRenderer($spec, %props, self, $childrenHtml, %htmlProps, self.childKeys($spec, %scope));
}

method childProps($spec, %scope) {
    my %props;
    for $spec<props>.list -> $prop {
        my $value = self.childPropValue($prop, %scope);
        if $prop<name> ne '...' {
            %props{$prop<name>} = $value;
        } elsif $value.defined {
            die 'Component prop spread must be an object' unless $value ~~ Associative;
            for $value.kv -> $name, $item { %props{$name} = $item }
        }
    }
    if $spec<children>:exists {
        %props<children> = (self.renderMarkup($spec<children>, %scope) but RenderedMarkup);
    }
    %props;
}

method childPropValue($prop, %scope) {
    return self.renderMarkup($prop<markup>, %scope) but RenderedMarkup if $prop<markup>:exists;
    return $prop<value> unless ($prop<from>:exists) || ($prop<expr>:exists);
    my $value = ($prop<from>:exists) ?? %!data{$prop<from>} !! self.evaluate($prop<expr>, %scope);
    return $value if $value !~~ Str || $value ~~ RenderedMarkup;
    my $source = $prop<from> // self.htmlPropName($prop<expr>);
    %!htmlProps{$source}:exists ?? ($value but RenderedMarkup) !! $value;
}

# One key per enclosing loop: the authored key, or the row's index or position.
method childKeys($spec, %scope) {
    my @keys;
    for ($spec<rowPath> // []).list.kv -> $depth, $step {
        my $frame = %scope{$spec<rowFrames>[$depth]};
        @keys.push($step<keyParsed>.defined
            ?? self.evaluate($step<keyParsed>, $frame<scope>)
            !! ($step<index>.defined ?? $frame<index> !! $frame<ordinal>));
    }
    @keys;
}

method renderMarkup(Str $template, %scope = {}) {
    my %context = %!data;
    %context<bf> = self;
    %context<bfScope> = $!scope;
    my $wrapped = $template;
    for %scope.keys.sort -> $name {
        die 'Invalid loop row name' unless $name ~~ /^ <[a..zA..Z_]> <[a..zA..Z_0..9]>* $/;
        %context{$name} = %scope{$name};
        %context{"bfMarkupRow_$name"} = [%scope{$name}];
        $wrapped = '<@.bfMarkupRow_' ~ $name ~ ' : $' ~ $name ~ '>' ~ $wrapped ~ '</@>';
    }
    parse-template($wrapped).render(%context);
}

method provider(Str $id, *@rows) {
    my $spec = %!providers{$id} // die "Missing provider $id";
    my %scope;
    for $spec<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    my $name = $spec<contextName>;
    my $had = %!contexts{$name}:exists;
    my $old = %!contexts{$name};
    %!contexts{$name} = self.evaluate($spec<value>, %scope);
    LEAVE { $had ?? (%!contexts{$name} = $old) !! (%!contexts{$name}:delete) }
    my %context = %!data;
    %context<bf> = self;
    %context<bfScope> = $!scope;
    for %scope.kv -> $key, $value { %context{$key} = $value }
    my $html = parse-template($spec<children>).render(%context);
    $html;
}

method eval(Str $id, *@rows) {
    my %entry = %!expressions{$id};
    my %scope;
    for %entry<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    self.evaluate(%entry<ast>, %scope);
}

method present(Str $id, *@rows) { self.eval($id, |@rows).defined }

method attr(Str $id, *@rows) { escape-attr(js-string(self.eval($id, |@rows))) }

method keyAttr(Str $id, *@rows) { escape-attr(js-string(self.eval($id, |@rows))).subst("'", '&#39;', :g) }

method html(Str $id, *@rows) {
    my $value = self.eval($id, |@rows);
    return '' unless $value.defined;
    return $!childrenHtml if $!childrenHtml.defined && $value ~~ Str && $value eq $!childrenHtml;
    $value.Str.trans(['&', '<', '>', '"'] => ['&amp;', '&lt;', '&gt;', '&quot;']);
}

method text(Str $id, *@rows) {
    my $value = self.eval($id, |@rows);
    return '' unless $value.defined && $value !~~ Bool;
    my $name = self.htmlPropName(%!expressions{$id}<ast>);
    return $value.Str if $value ~~ RenderedMarkup;
    return $value.Str if %!htmlProps{$name}:exists;
    escape-attr(js-string($value)).subst("'", '&#39;', :g);
}

method htmlPropName($ast --> Str) {
    my $name = $ast<kind> eq 'identifier' ?? $ast<name>
        !! ($ast<kind> eq 'member' && $ast<object><kind> eq 'identifier'
            ?? ($ast<object><name> eq $!propsObjectName ?? $ast<property> !! $ast<object><name> ~ '.' ~ $ast<property>) !! '');
    $name // '';
}

method inheritHtmlProp($seed) {
    my $source = $seed<from> // ($seed<expr>:exists ?? self.htmlPropName($seed<expr>) !! '');
    %!htmlProps{$seed<name>} = True if %!htmlProps{$source}:exists;
}

method indexed(Str $id, *@rows) {
    my $items = self.eval($id, |@rows);
    return $items.list.kv.map(-> $index, $value { { index => $index, value => $value } }).Array;
}

method keys(Str $id, *@rows) {
    my $items = self.eval($id, |@rows);
    return (^$items.elems).Array;
}

method sortValues($items, $comparator, %scope = {}) {
    die 'Sort comparator must be an arrow' unless $comparator<kind> eq 'arrow' && $comparator<params>.elems == 2;
    my ($leftName, $rightName) = $comparator<params>.list;
    $items.list.sort(-> $left, $right {
        my %rowScope = %scope;
        %rowScope{$leftName} = $left;
        %rowScope{$rightName} = $right;
        my $score = self.evaluate($comparator<body>, %rowScope);
        $score ~~ Order ?? $score !! $score.Numeric <=> 0;
    }).Array;
}

method invokeArrow($arrow, @args, %scope = {}) {
    die 'Expected an arrow expression' unless $arrow<kind> eq 'arrow';
    die 'Unsupported default, rest, async or generator callback' if $arrow<defaults> || $arrow<rest> || $arrow<callKind>;
    my %callScope = %scope;
    for $arrow<params>.list.kv -> $index, $name { %callScope{$name} = @args[$index] }
    self.evaluate($arrow<body>, %callScope);
}

method flattenValues($items, Int $depth) {
    my @out;
    for $items.list -> $value {
        if $value ~~ Positional && $depth != 0 {
            @out.append(self.flattenValues($value, $depth < 0 ?? -1 !! $depth - 1).list);
        } else {
            @out.push($value);
        }
    }
    @out.Array;
}

method sorted(Str $id, *@rows) {
    my $spec = %!sorts{$id} // die "Missing sort $id";
    my %scope;
    for $spec<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    self.sortValues(self.evaluate($spec<array>, %scope), $spec<comparator>, %scope);
}

method indexedSorted(Str $id, *@rows) {
    self.sorted($id, |@rows).list.kv.map(-> $index, $value { { index => $index, value => $value } }).Array;
}

method preambleRows(Str $id, *@rows) {
    my $spec = %!preambles{$id} // die "Missing preamble $id";
    my %outer;
    for $spec<rows>.list.kv -> $index, $name { %outer{$name} = @rows[$index] }
    my $source = self.evaluate($spec<array>, %outer);
    my @items = $source.list;
    my @keys;
    if $spec<objectIteration>.defined {
        die 'Object iteration requires a map' unless $source ~~ Associative;
        @keys = $source.keys.sort;
        @items = $spec<objectIteration> eq 'keys' ?? @keys !! @keys.map({ $source{$_} });
    }
    @items = (^@items.elems).Array if ($spec<iterationShape> // '') eq 'keys';
    my &filtered = -> @values {
        $spec<filter>:exists
            ?? @values.grep(-> $item {
                my %scope = %outer;
                %scope{$spec<filter><param>} = $item;
                js-truthy(self.evaluate($spec<filter><predicate>, %scope));
            }).Array
            !! @values.Array;
    };
    @items = &filtered(@items) if ($spec<chainOrder> // '') eq 'filter-sort';
    @items = self.sortValues(@items, $spec<sort>, %outer) if $spec<sort>:exists;
    @items = &filtered(@items) unless ($spec<chainOrder> // '') eq 'filter-sort';
    my @output;
    for @items.kv -> $index, $item {
        my %scope = %outer;
        %scope{$spec<param>} = $item;
        my $rowIndex = $spec<objectIteration>.defined && $spec<objectIteration> eq 'entries' ?? @keys[$index] !! $index;
        %scope{$spec<index>} = $rowIndex if $spec<index>.defined;
        my %locals;
        for ($spec<bindings> // []).list -> $binding {
            my $value = $item;
            for $binding<segments>.list -> $segment {
                if $segment<kind> eq 'field' {
                    $value = $segment<key> eq 'length' && ($value ~~ Positional || $value ~~ Str)
                        ?? ($value ~~ Str ?? $value.chars !! $value.elems)
                        !! $value{$segment<key>};
                } else {
                    $value = $value[$segment<index>];
                }
            }
            if $binding<rest>:exists {
                if $binding<rest><kind> eq 'object' {
                    my %remaining = $value.Hash;
                    for $binding<rest><exclude>.list -> $excluded { %remaining{$excluded<key>}:delete }
                    $value = %remaining;
                } else {
                    $value = $value.list.skip($binding<rest><from>).Array;
                }
            }
            %scope{$binding<name>} = $value;
            %locals{$binding<name>} = $value;
        }
        for $spec<declarations>.list -> $declaration {
            my $value = self.evaluate($declaration<valueParsed>, %scope);
            %scope{$declaration<name>} = $value;
            %locals{$declaration<name>} = $value;
        }
        @output.push({ value => $item, index => $rowIndex, ordinal => $index, locals => %locals, scope => %scope });
    }
    @output.Array;
}

method attrs(Str $id, *@rows) {
    my $spec = %!attributes{$id} // die "Missing attributes $id";
    my %scope;
    for $spec<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    my %values;
    my @order;
    my %spreadNames = className => 'class', htmlFor => 'for', crossOrigin => 'crossorigin', httpEquiv => 'http-equiv', itemProp => 'itemprop', fetchPriority => 'fetchpriority', noModule => 'nomodule', formAction => 'formaction';
    my &put = -> $name, $item {
        my $old = @order.first({ $name.lc eq 'hidden' ?? $_ eq $name !! $_.lc eq $name.lc }, :k);
        if $old.defined {
            @order[$old] = $name;
        } else {
            @order.push($name);
        }
        %values{$name} = $item;
    };
    for $spec<entries>.list -> $entry {
        my $name = $entry<name>;
        my $value = $entry<value>;
        if $value<kind> eq 'spread' {
            my $bag = self.evaluate($value<parsed>, %scope);
            next unless $bag.defined;
            die 'Element attribute spread must be an object' unless $bag ~~ Associative;
            for spread-keys($bag) -> $key {
                my $item = $bag{$key};
                my $attr = %spreadNames{$key} // $key;
                &put($attr, $item);
            }
        } elsif $value<kind> eq 'literal' {
            &put($name, $value<value>);
        } elsif $value<kind> eq 'boolean-attr' || $value<kind> eq 'boolean-shorthand' {
            &put($name, True);
        } elsif $value<kind> eq 'expression' {
            my $result = self.evaluate($value<parsed>, %scope);
            next if !$result.defined && $entry<skipUndefined>;
            &put($name, $result);
        } elsif $value<kind> eq 'template' {
            my @parts;
            for $value<parts>.list -> $part {
                given $part<type> {
                    when 'string' { @parts.push($part<value>) }
                    when 'expression' { @parts.push(self.evaluate($part<parsed>, %scope).Str) }
                    when 'ternary' { @parts.push(js-truthy(self.evaluate($part<parsedCondition>, %scope)) ?? $part<whenTrue> !! $part<whenFalse>) }
                    when 'lookup' { @parts.push($part<cases>{self.evaluate($part<parsedKey>, %scope)} // '') }
                    default { die "Unsupported template attribute part {$part<type>}" }
                }
            }
            &put($name, @parts.join);
        } else {
            die "Unsupported attribute kind {$value<kind>}";
        }
    }
    my %boolean = set <allowFullScreen async autoFocus autoPlay checked controls default defer disabled formNoValidate hidden inert loop multiple muted noModule noValidate open playsInline readOnly required reversed selected>;
    my @output;
    for @order -> $name {
        my $value = %values{$name};
        next unless $value.defined;
        next unless $name ~~ /^ <[A..Za..z_:]> <[A..Za..z0..9_.:\-]>* $/;
        next if $name eq 'key' || $name.lc.starts-with('on');
        if %boolean{$name}:exists {
            @output.push($name) if js-truthy($value);
        } else {
            my $text = $value ~~ Bool ?? ($value ?? 'true' !! 'false') !! $value.Str;
            @output.push($name ~ '="' ~ escape-attr($text) ~ '"');
        }
    }
    @output.join(' ');
}

method rawText(Str $id, *@rows) {
    my $spec = %!rawTexts{$id} // die "Missing raw text $id";
    my %scope;
    for $spec<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    my $source = $spec<parts>.map(-> $part {
        if $part<text>:exists {
            $part<text>;
        } else {
            my $value = self.evaluate($part<ast>, %scope);
            !$value.defined ?? '' !! ($value ~~ Bool ?? ($value ?? 'true' !! 'false') !! $value.Str);
        }
    }).join;
    my @chars = $source.comb;
    my @output;
    for @chars.kv -> $index, $char {
        my $next = @chars[$index + 1] // '';
        my $code = $next.chars ?? $next.ord !! 0;
        my $letter = (65 <= $code <= 90) || (97 <= $code <= 122);
        my $rewrite = ($char eq '<' && ($letter || $next eq '/' || $next eq '!' || $next eq '?'))
            || ($char eq '&' && ($letter || $next eq '#'));
        if $rewrite {
            my $slashes = 0;
            while $slashes < @output.elems && @output[@output.elems - $slashes - 1] eq '\\' { $slashes++ }
            @output.pop if $slashes % 2;
            @output.push($spec<tag> eq 'style'
                ?? ($char eq '<' ?? '\\3c ' !! '\\26 ')
                !! ($char eq '<' ?? '\\u003c' !! '\\u0026'));
        } else {
            @output.push($char);
        }
    }
    @output.join;
}

method indexAccess($node, %scope) {
    my $object = self.evaluate($node<object>, %scope);
    return Nil if $node<optional> && !$object.defined;
    my $index = self.evaluate($node<index>, %scope);
    return $object{$index} if $object ~~ Associative;
    return $object[$index.Int] if $object ~~ Positional;
    die 'Unsupported index access';
}

method evaluate($node, %scope = {}) {
    given $node<kind> {
        when 'literal' { return $node<value> }
        when 'identifier' {
            return Nil if $node<name> eq 'undefined';
            return %scope{$node<name>} if %scope{$node<name>}:exists;
            return %!data{$node<name>};
        }
        when 'member' {
            my $object = self.evaluate($node<object>, %scope);
            my $key = $node<property>;
            return Nil unless $object.defined;
            return $object{$key} if $object ~~ Associative;
            return $object.elems if $key eq 'length' && $object ~~ Positional;
            return $object.chars if $key eq 'length' && $object ~~ Str;
            return $object[$key.Int] if $object ~~ Positional && $key ~~ /^\d+$/;
            die "Unsupported member $key";
        }
        when 'index-access' { return self.indexAccess($node, %scope) }
        when 'array-literal' { return $node<elements>.map({ self.evaluate($_, %scope) }).Array }
        when 'object-literal' {
            my $value = LiteralObject.new;
            for $node<properties>.list -> $property {
                if $property<kind> eq 'spread' {
                    my $spread = self.evaluate($property<expr>, %scope);
                    for spread-keys($spread) -> $key { $value.put($key, $spread{$key}) }
                } else {
                    $value.put($property<key>, self.evaluate($property<value>, %scope));
                }
            }
            return $value;
        }
        when 'unary' {
            my $value = self.evaluate($node<argument>, %scope);
            given $node<op> {
                when '!' { return !js-truthy($value) }
                when '-' { return -$value }
                when '+' { return +$value }
                default { die "Unsupported unary operator {$node<op>}" }
            }
        }
        when 'binary' {
            my $left = self.evaluate($node<left>, %scope);
            my $right = self.evaluate($node<right>, %scope);
            given $node<op> {
                when '+' { return $left ~~ Str || $right ~~ Str ?? $left.Str ~ $right.Str !! $left + $right }
                when '-' { return $left - $right }
                when '*' { return $left * $right }
                when '/' { return $left / $right }
                when '%' { return $left % $right }
                when '===' { return $left eqv $right }
                when '!==' { return !($left eqv $right) }
                when '==' { return $left eqv $right }
                when '!=' { return !($left eqv $right) }
                when '<' { return $left < $right }
                when '<=' { return $left <= $right }
                when '>' { return $left > $right }
                when '>=' { return $left >= $right }
                default { die "Unsupported binary operator {$node<op>}" }
            }
        }
        when 'logical' {
            my $left = self.evaluate($node<left>, %scope);
            return $left.defined ?? $left !! self.evaluate($node<right>, %scope) if $node<op> eq '??';
            return js-truthy($left) ?? self.evaluate($node<right>, %scope) !! $left if $node<op> eq '&&';
            return js-truthy($left) ?? $left !! self.evaluate($node<right>, %scope) if $node<op> eq '||';
        }
        when 'conditional' {
            return self.evaluate(js-truthy(self.evaluate($node<test>, %scope)) ?? $node<consequent> !! $node<alternate>, %scope);
        }
        when 'template-literal' {
            return $node<parts>.map({ $_<type> eq 'string' ?? $_<value> !! self.evaluate($_<expr>, %scope).Str }).join;
        }
        when 'array-method' {
            my $object = self.evaluate($node<object>, %scope);
            my @args = $node<args>.map({ self.evaluate($_, %scope) });
            if $object ~~ Str {
                given $node<method> {
                    when 'trim' { return $object.trim }
                    when 'trimStart' { return $object.trim-leading }
                    when 'trimEnd' { return $object.trim-trailing }
                    when 'includes' { return $object.contains(js-string(@args[0] // Nil)) }
                    when 'startsWith' {
                        my $start = @args.elems > 1 ?? (@args[1].Int, 0).max !! 0;
                        return $object.substr($start).starts-with(js-string(@args[0] // Nil));
                    }
                    when 'endsWith' {
                        my $end = @args.elems > 1 ?? ((@args[1].Int, 0).max, $object.chars).min !! $object.chars;
                        return $object.substr(0, $end).ends-with(js-string(@args[0] // Nil));
                    }
                    when 'slice' {
                        my $start = @args.elems ?? @args[0].Int !! 0;
                        my $end = @args.elems > 1 ?? @args[1].Int !! $object.chars;
                        $start = ((($start < 0 ?? $object.chars + $start !! $start), 0).max, $object.chars).min;
                        $end = ((($end < 0 ?? $object.chars + $end !! $end), 0).max, $object.chars).min;
                        return $object.substr($start, ($end - $start, 0).max);
                    }
                    when 'split' {
                        my $separator = @args.elems ?? js-string(@args[0]) !! Nil;
                        my @parts = !$separator.defined ?? ($object,) !! $separator eq '' ?? $object.comb !! $object.split($separator);
                        return @args.elems > 1 ?? @parts.head((@args[1].Int, 0).max).Array !! @parts.Array;
                    }
                    when 'replace' { return $object.subst(js-string(@args[0]), js-string(@args[1])) }
                    when 'replaceAll' { return $object.subst(js-string(@args[0]), js-string(@args[1]), :g) }
                    when 'repeat' { return $object x @args[0].Int }
                    when 'padStart' | 'padEnd' {
                        my $length = @args[0].Int - $object.chars;
                        my $pad = @args.elems > 1 ?? js-string(@args[1]) !! ' ';
                        return $object if $length <= 0 || $pad eq '';
                        my $filler = ($pad x (($length / $pad.chars).ceiling)).substr(0, $length);
                        return $node<method> eq 'padStart' ?? $filler ~ $object !! $object ~ $filler;
                    }
                }
            }
            given $node<method> {
                when 'join' { return $object.list.map({ js-string($_) }).join(@args.elems ?? js-string(@args[0]) !! ',') }
                when 'toUpperCase' { return $object.Str.uc }
                when 'toLowerCase' { return $object.Str.lc }
                when 'flat' {
                    my $depth = $node<args>.elems && $node<args>[0]<kind> eq 'identifier' && $node<args>[0]<name> eq 'Infinity'
                        ?? -1 !! (@args.elems ?? @args[0].Int !! 1);
                    return self.flattenValues($object, $depth);
                }
                when 'at' {
                    my $index = @args.elems ?? @args[0].Int !! 0;
                    $index += $object.elems if $index < 0;
                    return 0 <= $index < $object.elems ?? $object[$index] !! Nil;
                }
                when 'slice' {
                    my $start = @args.elems ?? @args[0].Int !! 0;
                    my $end = @args.elems > 1 ?? @args[1].Int !! $object.elems;
                    $start = ((($start < 0 ?? $object.elems + $start !! $start), 0).max, $object.elems).min;
                    $end = ((($end < 0 ?? $object.elems + $end !! $end), 0).max, $object.elems).min;
                    return $end > $start ?? $object.list[$start ..^ $end].Array !! [];
                }
                when 'concat' {
                    my @values = $object.list;
                    for @args -> $arg { $arg ~~ Positional ?? @values.append($arg.list) !! @values.push($arg) }
                    return @values.Array;
                }
                when 'reverse' {
                    my @reversed = $object.list.reverse;
                    $object.splice(0, $object.elems, |@reversed) if $object ~~ Array;
                    return $object ~~ Array ?? $object !! @reversed.Array;
                }
                when 'toReversed' { return $object.list.reverse.Array }
                when 'indexOf' | 'lastIndexOf' | 'includes' {
                    my @indices = ^$object.elems;
                    @indices = @indices.reverse if $node<method> eq 'lastIndexOf';
                    for @indices -> $index {
                        next unless $object[$index] eqv (@args[0] // Nil);
                        return True if $node<method> eq 'includes';
                        return $index;
                    }
                    return False if $node<method> eq 'includes';
                    return -1;
                }
                default { die "Unsupported array method {$node<method>}" }
            }
        }
        when 'call' {
            my $callee = $node<callee>;
            if $callee<kind> eq 'member' && $callee<property> eq any(<reduce reduceRight>) && $node<args>.elems >= 1 && $node<args>[0]<kind> eq 'arrow' {
                my $items = self.evaluate($callee<object>, %scope);
                my @indices = ^$items.elems;
                @indices = @indices.reverse if $callee<property> eq 'reduceRight';
                my $acc = $node<args>.elems > 1 ?? self.evaluate($node<args>[1], %scope) !! Nil;
                die 'Reduce of empty array without initial value' if !@indices.elems && $node<args>.elems == 1;
                $acc = $items[@indices.shift] if $node<args>.elems == 1;
                for @indices -> $index {
                    $acc = self.invokeArrow($node<args>[0], [$acc, $items[$index], $index, $items], %scope);
                }
                return $acc;
            }
            if $callee<kind> eq 'identifier' && $callee<name> eq 'useContext' && $node<args>.elems == 1 && $node<args>[0]<kind> eq 'identifier' {
                my $name = $node<args>[0]<name>;
                return %!contexts{$name} if %!contexts{$name}:exists;
                return self.evaluate(%!contextDefaults{$name}, %scope) if %!contextDefaults{$name}:exists;
                die "Missing context $name";
            }
            if $callee<kind> eq 'member' && $callee<property> eq any(<filter map flatMap find findIndex findLast findLastIndex some every>) && $node<args>.elems >= 1 && $node<args>.elems <= 2 && $node<args>[0]<kind> eq 'arrow' {
                my $items = self.evaluate($callee<object>, %scope);
                my $arrow = $node<args>[0];
                my @result;
                my @indices = ^$items.elems;
                @indices = @indices.reverse if $callee<property> eq 'findLast' || $callee<property> eq 'findLastIndex';
                for @indices -> $index {
                    my $item = $items[$index];
                    my $value = self.invokeArrow($arrow, [$item, $index, $items], %scope);
                    given $callee<property> {
                        when 'filter' { @result.push($item) if js-truthy($value) }
                        when 'map' { @result.push($value) }
                        when 'flatMap' { $value ~~ Positional ?? @result.append($value.list) !! @result.push($value) }
                        when 'find' { return $item if js-truthy($value) }
                        when 'findLast' { return $item if js-truthy($value) }
                        when 'findIndex' | 'findLastIndex' { return $index if js-truthy($value) }
                        when 'some' { return True if js-truthy($value) }
                        when 'every' { return False unless js-truthy($value) }
                    }
                }
                return False if $callee<property> eq 'some';
                return True if $callee<property> eq 'every';
                return Nil if $callee<property> eq 'find';
                return Nil if $callee<property> eq 'findLast';
                return -1 if $callee<property> eq 'findIndex' || $callee<property> eq 'findLastIndex';
                return @result.Array;
            }
            if $callee<kind> eq 'member' && ($callee<property> eq 'sort' || $callee<property> eq 'toSorted') && $node<args>.elems == 1 {
                return self.sortValues(self.evaluate($callee<object>, %scope), $node<args>[0], %scope);
            }
            if $callee<kind> eq 'member' && $callee<property> eq 'localeCompare' && $node<args>.elems >= 1 {
                my $left = self.evaluate($callee<object>, %scope);
                my $right = self.evaluate($node<args>[0], %scope);
                return (js-string($left) cmp js-string($right)).Int;
            }
            if $callee<kind> eq 'arrow' {
                my @args = $node<args>.map({ self.evaluate($_, %scope) });
                return self.invokeArrow($callee, @args, %scope);
            }
            if $callee<kind> eq 'identifier' && $node<args>.elems == 0 {
                return %scope{$callee<name>} if %scope{$callee<name>}:exists;
                return %!data{$callee<name>} if %!data{$callee<name>}:exists;
            }
            if $callee<kind> eq 'identifier' && $callee<name> eq 'String' && $node<args>.elems == 1 {
                return js-string(self.evaluate($node<args>[0], %scope));
            }
            die 'Unsupported call';
        }
        default { die "Unsupported expression kind {$node<kind>}" }
    }
}

sub js-truthy($value) {
    return False unless $value.defined;
    return True if $value ~~ Positional || $value ~~ Associative;
    return so $value;
}

sub js-string($value) {
    return '' unless $value.defined;
    return $value ?? 'true' !! 'false' if $value ~~ Bool;
    return $value.list.map({ js-string($_) }).join(',') if $value ~~ Positional;
    $value.Str;
}

sub escape-attr($value) {
    $value.Str.trans(['&', '"', '<', '>'] => ['&amp;', '&quot;', '&lt;', '&gt;']);
}
