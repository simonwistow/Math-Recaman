#!perl
use 5.006;
use strict;
use warnings;
use Test::More;

use Math::Recaman;

plan skip_all => "No Math::BigInt installed" unless $Math::Recaman::USING_BIGINT;
require 't/03-sequence-a008336-common.pl';
is($Math::Recaman::USING_BIGINT, 1, "Used Math::BigInt");