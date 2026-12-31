package OJ;
# 按文件里的顺序读写 JSON（对象的键保持原来的次序）
use strict; use warnings; use utf8;
sub new_obj { return { __k => [] } }
sub keys_of { return @{ $_[0]{__k} } }
sub parse {
  my ($t) = @_; my $p = 0; $t =~ s/^\x{FEFF}//;
  my $ws = sub { pos($t) = $p; $t =~ /\G\s*/gc; $p = pos($t); };
  my $val;
  my $str = sub {
    pos($t) = $p; $t =~ /\G"((?:[^"\\]|\\.)*)"/gcs or die "string expected at $p: ".substr($t,$p,40);
    my $s = $1; $p = pos($t);
    $s =~ s{\\(u[0-9a-fA-F]{4}|.)}{ my $c=$1; $c =~ /^u(....)/ ? chr(hex $1) : $c eq 'n' ? "\n" : $c eq 't' ? "\t" : $c eq 'r' ? "\r" : $c eq 'b' ? "\b" : $c eq 'f' ? "\f" : $c }ge;
    return $s;
  };
  $val = sub {
    $ws->(); my $c = substr($t,$p,1);
    if ($c eq '{') {
      $p++; my $o = new_obj(); $ws->();
      if (substr($t,$p,1) eq '}') { $p++; return $o }
      while (1) {
        $ws->(); my $k = $str->(); $ws->(); substr($t,$p,1) eq ':' or die "colon expected at $p after $k"; $p++;
        die "key $k twice" if exists $o->{$k};
        push @{$o->{__k}}, $k; $o->{$k} = $val->(); $ws->();
        my $d = substr($t,$p,1); $p++;
        last if $d eq '}'; $d eq ',' or die "comma expected at $p after $k: ".substr($t,$p-20,40);
      }
      return $o;
    }
    if ($c eq '[') {
      $p++; my @a; $ws->(); if (substr($t,$p,1) eq ']') { $p++; return \@a }
      while (1) { push @a, $val->(); $ws->(); my $d = substr($t,$p,1); $p++; last if $d eq ']'; $d eq ',' or die "comma expected in list at $p: ".substr($t,$p-20,40); }
      return \@a;
    }
    if ($c eq '"') { return $str->() }
    pos($t) = $p; $t =~ /\G(true|false|null|-?[0-9.eE+-]+)/gc or die "value expected at $p: ".substr($t,$p,40);
    $p = pos($t); my $w = $1; return \$w;
  };
  my $r = $val->(); $ws->(); die "text after the end at $p" if $p < length $t; return $r;
}
sub q_ { my $s = shift; $s =~ s/(["\\])/\\$1/g; $s =~ s/\n/\\n/g; return "\"$s\"" }
sub dump_ {
  my ($v,$ind) = @_; $ind //= '';
  if (ref $v eq 'HASH') {
    my @k = @{$v->{__k}}; return '{}' unless @k;
    return "{\n" . join(",\n", map { "$ind  ".q_($_).": ".dump_($v->{$_}, "$ind  ") } @k) . "\n$ind}";
  }
  if (ref $v eq 'ARRAY') { return '[' . join(', ', map { dump_($_, $ind) } @$v) . ']' }
  if (ref $v eq 'SCALAR') { return $$v }
  return q_($v);
}
sub slurp { my $f = shift; open my $h, '<:raw', $f or die "$f: $!"; local $/; my $b = <$h>; close $h; utf8::decode($b) or die "$f is not UTF-8"; return $b }
sub flat {   # 每条文字一个路径
  my ($v,$path,$out) = @_; $out ||= []; $path //= '';
  if (ref $v eq 'HASH') { flat($v->{$_}, $path eq '' ? $_ : "$path.$_", $out) for @{$v->{__k}} }
  elsif (ref $v eq 'ARRAY') { flat($v->[$_], "$path\[$_\]", $out) for 0..$#$v }
  else { push @$out, [$path, $v] }
  return $out;
}
1;
