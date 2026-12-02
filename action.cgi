#!/usr/bin/perl
# action.cgi - start, stop or restart the isolated restreamer.

require './restreamconf-lib.pl';
&ReadParse();

my $action = $in{'action'} || '';
&error($text{'action_invalid'}) if ($action !~ /^(start|stop|restart)$/);

my $data = restreamconf_read_config();
my @messages;
if ($action eq 'stop' || $action eq 'restart') {
    push(@messages, restreamconf_stop_services());
}
if ($action eq 'start' || $action eq 'restart') {
    push(@messages, restreamconf_apply_services($data));
}
restreamconf_save_result($action, @messages);
&redirect('index.cgi?saved=1&tab=monitoring');
