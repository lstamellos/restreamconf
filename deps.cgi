#!/usr/bin/perl
# deps.cgi - install the missing dependencies (button on the Diagnostics page).

require './restreamconf-lib.pl';
&ReadParse();
&error($text{'deps_post_only'}) if (($ENV{'REQUEST_METHOD'} || '') ne 'POST');

my @messages = restreamconf_deps_install(1);
restreamconf_save_result('deps', @messages);
&redirect('index.cgi?saved=1');
