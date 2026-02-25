#!/usr/bin/perl -w
#
# capgen.pl -- a static site generator for Gemini capsules
#
# Copyright (c)2026 Kevin Boone, GPLv3.0
#
# Note that at present, this file just runs capgen_build.pl

use strict;

my $binname = "$0";
$binname = `readlink "$binname"`;
my $binbase = `dirname "$binname"`;
chomp $binbase;

my $capgen_build="${binbase}/capgen_build.pl";

system ("$capgen_build @ARGV");
