unit module BarefootJS::Cro::ScopeId;

# Cro renders the document unit only. Regions, permanent nodes, fragments
# and async domains are represented here for the shared scope-id contract.
sub fnv1a32(Str $text --> Int) is export {
    my $hash = 0x811c9dc5;
    for $text.encode('utf8').list -> $byte {
        $hash = (($hash +^ $byte) * 0x01000193) +& 0xffffffff;
    }
    $hash;
}

sub escapeUnitName(Str $text --> Str) is export {
    $text.encode('utf8').list.map(-> $b {
        (48 <= $b <= 57 || 65 <= $b <= 90 || 97 <= $b <= 122)
            ?? $b.chr !! sprintf('-%02x', $b)
    }).join;
}

sub unitTag(%unit --> Str) is export {
    given %unit<kind> {
        when 'document'  { '' }
        when 'region'    { '.' ~ escapeUnitName(%unit<id>) }
        when 'permanent' { '~' ~ escapeUnitName(%unit<key>) }
        when 'fragment'  { '^' ~ escapeUnitName(%unit<namespace>) }
        default { die "Unknown scope unit $_" }
    }
}

sub asyncTag($ordinals = [] --> Str) is export {
    $ordinals.list.map(-> $n {
        die 'Invalid async ordinal' unless $n ~~ Int && $n !~~ Bool && 0 <= $n <= 9007199254740991;
        ':' ~ $n.base(36).lc
    }).join;
}

sub rowKeyText($key --> Str) is export {
    die 'Invalid scope row key' unless $key ~~ Str || ($key ~~ Real && $key !~~ Bool && -Inf < $key < Inf);
    $key.Str;
}

sub rowPath(Str $prefix, *@keys --> Str) is export {
    $prefix ~ @keys.map(-> $key {
        my $text = rowKeyText($key);
        $text.encode.bytes ~ ':' ~ $text
    }).join;
}

sub scopeIdInput(Str $name, %pos, Int $k --> Str) is export {
    my $tag = unitTag(%pos<unit>);
    (%pos<kind> eq 'child'
        ?? ('c', $tag, %pos<parent>, %pos<row>, $name, $k)
        !! ('r', $tag, %pos<path>, $name, $k)).join("\0");
}

sub base-id($name, %pos, $k) {
    my $suffix = (fnv1a32(scopeIdInput($name, %pos, $k)) % 2176782336).base(36).lc;
    $name ~ '_' ~ ('0' x (6 - $suffix.chars)) ~ $suffix;
}

sub scopeTag(%pos --> Str) is export {
    unitTag(%pos<unit>) ~ asyncTag(%pos<async> // []);
}

sub scopeId($name, %pos, $k = 0) is export {
    base-id($name, %pos, $k) ~ scopeTag(%pos);
}

sub mintScopeId(%used, $name, %pos) is export {
    my $tag = scopeTag(%pos);
    for 0..Inf -> $k {
        my $base = base-id($name, %pos, $k);
        next if %used{$base}:exists;
        %used{$base} = True;
        return $base ~ $tag;
    }
}
