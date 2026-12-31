#!/usr/bin/perl
# Puts the style sheets, scripts, pictures and the earlier page into page.html itself, so that index.html is one file that opens with a double click.
# usage, in this folder: perl bundle.pl page.html ../index.html
use strict; use warnings; use MIME::Base64;
my ($in, $out) = @ARGV; die "usage: perl bundle.pl page.html ../index.html\n" unless $out;
sub raw { my ($f) = @_; open my $h, '<:raw', $f or die "$f: $!\n"; local $/; return scalar <$h> }
sub slurp { my $s = raw($_[0]); $s =~ s/\r\n/\n/g; return $s }
my $page = slurp($in);
$page =~ s{<link rel="stylesheet" href="([^":]+)">}{"<style>\n" . slurp($1) . "</style>"}ge;
$page =~ s{<script src="([^":]+)"></script>}{"<script>\n" . slurp($1) . "</script>"}ge;
$page =~ s{<!-- embed (.*?) -->}{"<script>const EMBED = {" . join(',', map { "\"$_\":\"data:image/png;base64," . encode_base64(raw($_), '') . '"' } split ' ', $1) . "};</script>"}ge;
$page =~ s{(<script type="text/plain"[^>]*) data-file="([^"]+)">}{$1 . '>' . encode_base64(raw($2), '')}ge;
$page =~ s{(<!doctype html>\n)}{$1<!-- Made from source/page.html by source/bundle.pl. Change it there. -->\n}i;
open my $h, '>:raw', $out or die "$out: $!\n"; print $h $page; close $h;
print "$out ", length($page), " bytes\n";
