#!/usr/bin/env perl
#
# isql2csv.pl -- convert space-padded Sybase isql output to valid CSV
# Handles multi-line headers and data rows where tab-prefixed continuation lines
# contain ADDITIONAL COLUMNS (not text continuations)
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
  # Strip leading tab/spaces for detection
  $s =~ s/^[\t ]+//;
  return ($s =~ /-/) && ($s !~ /[^-\s,]/);  # only dashes, spaces, commas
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

sub trim_field {
  my ($s) = @_;
  # Trim whitespace
  $s =~ s/^\s+//;
  $s =~ s/\s+$//;
  # Also strip leading/trailing commas (isql format quirk)
  $s =~ s/^,+//;
  $s =~ s/,+$//;
  # Trim again in case comma removal exposed more whitespace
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

  my $line_len = length($line // '');

  for my $i (0 .. $#ranges) {
    my ($start, $len) = @{ $ranges[$i] };

    my $v = '';
    if ($start < $line_len) {
      if ($i == $#ranges) {
        $v = substr($line, $start);             # last column: take to end of line
      } else {
        $v = substr($line, $start, $len) // '';
      }
    }

    $v = trim_field($v) if $trim_fields;
    push @out, $v;
  }
  return @out;
}

# State variables
my @main_ranges;       # Column ranges from main underline
my @cont_ranges;       # Column ranges from continuation underline
my $has_continuation = 0;

my $prev_main;         # Previous main line (header or data)
my $prev_cont;         # Previous continuation line
my $prev_underline;    # Previous underline (main)
my $prev_underline_cont; # Previous underline continuation

my $in_rows = 0;
my $header_emitted = 0;

sub is_continuation_line {
  my ($line) = @_;
  return ($line =~ /^\t/);
}

sub strip_tab {
  my ($line) = @_;
  $line =~ s/^\t//;
  return $line;
}

sub output_row {
  my ($main_line, $cont_line) = @_;

  my @fields = slice_fields($main_line, \@main_ranges, $trim);

  if ($has_continuation && defined $cont_line) {
    my $stripped = strip_tab($cont_line);
    my @cont_fields = slice_fields($stripped, \@cont_ranges, $trim);
    push @fields, @cont_fields;
  }

  print join($sep, map { csv_escape($_) } @fields), "\n";
}

while (my $line = <STDIN>) {
  $line =~ s/\r?\n$//;

  # End markers commonly emitted by isql
  if ($line =~ /^\(\s*\d+\s+rows?\s+affected\s*\)\s*$/i) {
    # Flush pending row
    if ($in_rows && defined $prev_main) {
      output_row($prev_main, $prev_cont);
    }
    $in_rows = 0;
    $prev_main = undef;
    $prev_cont = undef;
    $header_emitted = 0;
    next;
  }

  my $is_cont = is_continuation_line($line);
  my $is_uline = is_underline($line);

  if (!$in_rows) {
    # Looking for header + underline pattern

    if ($is_cont) {
      if ($is_uline) {
        # Continuation of underline
        $prev_underline_cont = $line;
      } else {
        # Continuation of header
        $prev_cont = $line;
      }
      next;
    }

    if ($is_uline) {
      # Main underline line
      $prev_underline = $line;
      next;
    }

    # Check if we have collected header + underline (possibly with continuations)
    if (defined $prev_underline && defined $prev_main) {
      # Parse main column ranges
      @main_ranges = parse_ranges_from_underline($prev_underline);

      # Parse continuation column ranges if present
      if (defined $prev_underline_cont) {
        my $stripped = strip_tab($prev_underline_cont);
        @cont_ranges = parse_ranges_from_underline($stripped);
        $has_continuation = 1;
      } else {
        @cont_ranges = ();
        $has_continuation = 0;
      }

      # Emit header
      if ($emit_header && !$header_emitted) {
        my @hdr = slice_fields($prev_main, \@main_ranges, 1);
        if ($has_continuation && defined $prev_cont) {
          my $stripped = strip_tab($prev_cont);
          my @cont_hdr = slice_fields($stripped, \@cont_ranges, 1);
          push @hdr, @cont_hdr;
        }
        print join($sep, map { csv_escape($_) } @hdr), "\n";
        $header_emitted = 1;
      }

      $in_rows = 1;
      $prev_main = undef;
      $prev_cont = undef;
      $prev_underline = undef;
      $prev_underline_cont = undef;

      # Current line is first data row (unless blank)
      if ($line !~ /^\s*$/) {
        $prev_main = $line;
      }
      next;
    }

    # Store as potential header line
    $prev_main = $line;
    $prev_cont = undef;
    next;
  }

  # In data rows
  if ($line =~ /^\s*$/) {
    # Blank line - flush pending row and exit data mode
    if (defined $prev_main) {
      output_row($prev_main, $prev_cont);
    }
    $in_rows = 0;
    $prev_main = undef;
    $prev_cont = undef;
    next;
  }

  if ($is_cont) {
    # Continuation line for current data row
    $prev_cont = $line;
  } else {
    # New main data line - output previous row if exists
    if (defined $prev_main) {
      output_row($prev_main, $prev_cont);
    }
    # Start new data row
    $prev_main = $line;
    $prev_cont = undef;
  }
}

# Flush final row if any
if ($in_rows && defined $prev_main) {
  output_row($prev_main, $prev_cont);
}
