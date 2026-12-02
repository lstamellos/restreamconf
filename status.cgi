#!/usr/bin/perl
# status.cgi - live restreamer statistics as JSON for the Monitoring tab.

require './restreamconf-lib.pl';
require JSON::PP;

my $status = restreamconf_live_status(restreamconf_read_config());
print "Content-type: application/json; charset=UTF-8\n";
print "Cache-Control: no-store\n\n";
print JSON::PP->new->canonical(1)->encode($status);
