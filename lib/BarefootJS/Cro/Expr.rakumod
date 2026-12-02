unit class BarefootJS::Cro::Expr;

has %.data;
has %.expressions;
has %.children;
has &.childRenderer;
has $.scope;
has $.parentScope;
has $.mountSlot;
has $.isChild;
has $.propsJson;
has $.childrenHtml;

method values { %!data }
method set(Str $name, $value) { %!data{$name} = $value }
method childrenHtml {
    return $!childrenHtml if $!childrenHtml.defined;
    return '' unless %!data<children>.defined;
    %!data<children>.Str.trans(['&', '<', '>', '"'] => ['&amp;', '&lt;', '&gt;', '&quot;']);
}

method rootAttrs {
    return 'bf-r=""' ~ ($!propsJson eq '{}' ?? '' !! ' bf-p="' ~ escape-attr($!propsJson) ~ '"') unless $!isChild;
    return $!mountSlot.defined
        ?? 'bf-h="' ~ escape-attr($!parentScope) ~ '" bf-m="' ~ escape-attr($!mountSlot) ~ '"'
        !! '';
}

method child(Str $id, *@rows) {
    my $spec = %!children{$id} // die "Missing child $id";
    my %scope;
    for $spec<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    my %props;
    for $spec<props>.list -> $prop {
        %props{$prop<name>} = ($prop<from>:exists)
            ?? %!data{$prop<from>}
            !! (($prop<expr>:exists) ?? self.evaluate($prop<expr>, %scope) !! $prop<value>);
    }
    %props<children> = $spec<children> if $spec<children>:exists;
    &!childRenderer($spec, %props, self);
}

method eval(Str $id, *@rows) {
    my %entry = %!expressions{$id};
    my %scope;
    for %entry<rows>.list.kv -> $index, $name { %scope{$name} = @rows[$index] }
    self.evaluate(%entry<ast>, %scope);
}

method string(Str $id, *@rows) {
    my $value = self.eval($id, |@rows);
    return '' unless $value.defined;
    return $value ?? 'true' !! 'false' if $value ~~ Bool;
    return $value.Str;
}

method present(Str $id, *@rows) { self.eval($id, |@rows).defined }

method indexed(Str $id, *@rows) {
    my $items = self.eval($id, |@rows);
    return $items.list.kv.map(-> $index, $value { { index => $index, value => $value } }).Array;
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
        when 'index-access' {
            my $object = self.evaluate($node<object>, %scope);
            my $index = self.evaluate($node<index>, %scope);
            return $object{$index} if $object ~~ Associative;
            return $object[$index.Int] if $object ~~ Positional;
            die 'Unsupported index access';
        }
        when 'array-literal' { return $node<elements>.map({ self.evaluate($_, %scope) }).Array }
        when 'object-literal' {
            my %value;
            for $node<properties>.list -> $property {
                if $property<kind> eq 'spread' {
                    my %spread = self.evaluate($property<expr>, %scope).Hash;
                    for %spread.kv -> $key, $item { %value{$key} = $item }
                } else {
                    %value{$property<key>} = self.evaluate($property<value>, %scope);
                }
            }
            return %value;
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
        when 'call' {
            my $callee = $node<callee>;
            if $callee<kind> eq 'arrow' && $callee<params>.elems == 0 && $node<args>.elems == 0 {
                return self.evaluate($callee<body>, %scope);
            }
            if $callee<kind> eq 'identifier' && $node<args>.elems == 0 {
                return %scope{$callee<name>} if %scope{$callee<name>}:exists;
                return %!data{$callee<name>} if %!data{$callee<name>}:exists;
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

sub escape-attr($value) {
    $value.Str.trans(['&', '"', '<'] => ['&amp;', '&quot;', '&lt;']);
}
