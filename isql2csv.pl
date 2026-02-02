#!/usr/bin/env /usr/bin/perl
#
# isql2csv.pl -- convert space-padded Sybase isql output to valid CSV
# This reads isql output from STDIN, detects the header + dashed underline row, infers fixed column ranges, then emits properly CSV-escaped rows.
#
use strict;
use warnings;
use Getopt::Long;

my $emit_header = 1;
my $sep         = ',';
my $trim        = 1;

GetOptions(
  'header!'               => \$emit_header,   # --header / --noheader
  'sep=s'                 => \$sep,           # --sep ';'
  'trim!'                 => \$trim,          # --trim / --notrim
) or die "Usage: isql ... | isql2csv.pl [--noheader] [--sep ','] [--notrim]\n";

sub is_underline {
  my ($s) = @_;
  return ($s =~ /-/) && ($s !~ /[^-\s]/);      # only dashes/spaces, contains at least one dash
}

sub parse_ranges_from_underline {
  my ($u) = @_;
  my @r;
  while ($u =~ /(-+)/g) {
    my $len   = length($1);
    my $end   = pos($u);
    my $start = $end - $len;
    push @r, [$start, $len];
  }
  return @r;
}

sub trim_ws {
  my ($s) = @_;
  $s =~ s/^\s+//;
  $s =~ s/\s+$//;
  return $s;
}

sub csv_escape {
  my ($s) = @_;
  $s = '' if !defined $s;

  # quote if it contains separator, quote, or newline
  if ($s =~ /["\r\n]/ || $s =~ /\Q$sep\E/) {
    $s =~ s/"/""/g;
    return qq("$s");
  }
  return $s;
}

sub slice_fields {
  my ($line, $ranges_ref, $trim_fields) = @_;
  my @ranges = @$ranges_ref;
  my @out;

  for my $i (0 .. $#ranges) {
    my ($start, $len) = @{ $ranges[$i] };

    my $v;
    if ($i == $#ranges) {
      $v = substr($line, $start);             # last column: take to end of line
    } else {
      $v = substr($line, $start, $len);
    }

    $v = trim_ws($v) if $trim_fields;
    push @out, $v;
  }
  return @out;
}

my $prev = undef;
my @ranges;
my $in_rows = 0;

while (my $line = <STDIN>) {
  $line =~ s/\r?\n$//;

  # End markers commonly emitted by isql
  if ($line =~ /^\(\s*\d+\s+rows?\s+affected\s*\)\s*$/i) {
    $in_rows = 0;
    $prev    = undef;
    next;
  }

  if (!$in_rows) {
    if (defined $prev && is_underline($line)) {
      @ranges = parse_ranges_from_underline($line);

      # Build header from previous line using same column ranges
      my @hdr = slice_fields($prev, \@ranges, 1);
      if ($emit_header) {
        print join($sep, map { csv_escape($_) } @hdr), "\n";
      }

      $in_rows = 1;
      $prev    = undef;
      next;
    }

    $prev = $line;
    next;
  }

  # In data rows
  if ($line =~ /^\s*$/) {
    $in_rows = 0;
    $prev    = undef;
    next;
  }

  my @fields = slice_fields($line, \@ranges, $trim);
  print join($sep, map { csv_escape($_) } @fields), "\n";
}
