#!/usr/bin/perl

require './restreamconf-lib.pl';

&ReadParse();

my $data = {
    inputs => [],
    groups => [],
    streams => [],
};

my %input_ids;
my %input_ports;
my $input_rows = int($in{'input_rows'} || 0);
for (my $i = 0; $i < $input_rows; $i++) {
    my $name = $in{"input_name_$i"} || '';
    my $incoming_host = $in{"input_host_$i"} || '';
    my $incoming_port = $in{"input_port_$i"};
    $incoming_port = '' if (!defined($incoming_port));
    $name =~ s/^\s+|\s+$//g;
    $incoming_host =~ s/^\s+|\s+$//g;
    $incoming_port =~ s/^\s+|\s+$//g;
    next if ($name eq '' && $incoming_host eq '' && $incoming_port eq '');

    &error(&restreamconf_text('err_input_host_required', $i + 1)) if ($incoming_host eq '');
    &error(&restreamconf_text('err_input_host_chars', $i + 1)) if (!restreamconf_valid_host($incoming_host));
    &error(&restreamconf_text('err_input_port_range', $i + 1)) if (!restreamconf_valid_port($incoming_port));
    &error(&restreamconf_text('err_input_port_duplicate', int($incoming_port))) if ($input_ports{int($incoming_port)});
    &error(&restreamconf_text('err_input_port_stat', int($incoming_port))) if (int($incoming_port) == restreamconf_stat_port());

    my $id = $in{"input_id_$i"} || restreamconf_new_id('input', $i);
    $id =~ s/[^A-Za-z0-9_.-]/_/g;
    next if ($input_ids{$id});
    push(@{$data->{'inputs'}}, {
        id => $id,
        name => $name || 'Input ' . ($i + 1),
        incoming_host => $incoming_host,
        incoming_port => int($incoming_port),
    });
    $input_ids{$id} = 1;
    $input_ports{int($incoming_port)} = 1;
}

if (!@{$data->{'inputs'}}) {
    &error($text{'err_no_inputs'});
}
$data->{'incoming_host'} = $data->{'inputs'}->[0]->{'incoming_host'};
$data->{'incoming_port'} = $data->{'inputs'}->[0]->{'incoming_port'};
my $fallback_input = $data->{'inputs'}->[0]->{'id'};

my %group_ids;
my %pending_groups;
my $group_rows = int($in{'group_rows'} || 0);
for (my $i = 0; $i < $group_rows; $i++) {
    my $name = $in{"group_name_$i"} || '';
    $name =~ s/^\s+|\s+$//g;

    my $id = $in{"group_id_$i"} || restreamconf_new_id('group', $i);
    $id =~ s/[^A-Za-z0-9_.-]/_/g;
    next if ($pending_groups{$id});
    $pending_groups{$id} = {
        id => $id,
        enabled => $in{"group_enabled_$i"} ? 1 : 0,
        name => $name,
        index => $i,
    };

    next if ($name eq '');
    push(@{$data->{'groups'}}, {
        id => $id,
        enabled => $pending_groups{$id}->{'enabled'},
        name => $name,
    });
    $group_ids{$id} = 1;
}

my %stream_ids;
my $rows = int($in{'rows'} || 0);
for (my $i = 0; $i < $rows; $i++) {
    my $name = $in{"name_$i"} || '';
    my $url = $in{"url_$i"} || '';
    my $key = $in{"key_$i"} || '';
    $name =~ s/^\s+|\s+$//g;
    $url =~ s/^\s+|\s+$//g;
    $key =~ s/^\s+|\s+$//g;
    next if ($name eq '' && $url eq '' && $key eq '');

    my $full_url = restreamconf_normalize_stream_url($url, '');
    &error(&restreamconf_text('err_url_required', $i + 1)) if ($full_url eq '');
    # The protocol always follows the URL scheme.
    &error(&restreamconf_text('err_url_scheme', $i + 1)) if ($full_url !~ /^(rtmps?|icecasts?):\/\//i);
    my $protocol = lc($1);
    &error(&restreamconf_text('err_url_unsafe', $i + 1)) if ($full_url =~ /[\s;{}]/);
    my $audio = '';
    if ($protocol =~ /^icecast/) {
        # Icecast: the key field holds the source password, which only goes
        # into a private settings file, so any printable character is allowed.
        my $parsed = restreamconf_parse_icecast_url($url);
        &error(&restreamconf_text('err_icecast_url', $i + 1)) if (!$parsed);
        &error(&restreamconf_text('err_url_port', $i + 1)) if (!restreamconf_valid_port($parsed->{'port'}));
        &error(&restreamconf_text('err_icecast_password', $i + 1)) if ($key eq '');
        &error(&restreamconf_text('err_password_unsafe', $i + 1)) if ($key =~ /[\x00-\x1f\x7f]/);
        $audio = $in{"audio_$i"} || '';
        $audio = 'mp3_128' if (!restreamconf_valid_audio_format($audio));
    }
    else {
        &error(&restreamconf_text('err_key_unsafe', $i + 1)) if ($key =~ /[\s;{}]/);
        my $parsed = restreamconf_parse_rtmp_url(restreamconf_normalize_stream_url($url, $key));
        &error(&restreamconf_text('err_url_host', $i + 1)) if (!$parsed);
        &error(&restreamconf_text('err_url_port', $i + 1)) if (!restreamconf_valid_port($parsed->{'port'}));
    }

    my $group_id = $in{"group_$i"} || '';
    $group_id =~ s/[^A-Za-z0-9_.-]/_/g;
    if (!$group_ids{$group_id} && $pending_groups{$group_id}) {
        my $pending_group = $pending_groups{$group_id};
        push(@{$data->{'groups'}}, {
            id => $group_id,
            enabled => $pending_group->{'enabled'} ? 1 : 0,
            name => $pending_group->{'name'} || 'Group ' . ($pending_group->{'index'} + 1),
        });
        $group_ids{$group_id} = 1;
    }
    # Streams whose group no longer exists are moved to the first group below.
    $group_id = '' if (!$group_ids{$group_id});

    my $input_id = $in{"input_$i"} || $fallback_input;
    $input_id =~ s/[^A-Za-z0-9_.-]/_/g;
    $input_id = $fallback_input if (!$input_ids{$input_id});

    my $stream_id = $in{"id_$i"} || '';
    $stream_id =~ s/[^A-Za-z0-9_.-]/_/g;
    $stream_id = restreamconf_new_id('stream', $i) if ($stream_id eq '' || $stream_ids{$stream_id});
    $stream_ids{$stream_id} = 1;

    push(@{$data->{'streams'}}, {
        id => $stream_id,
        enabled => $in{"enabled_$i"} ? 1 : 0,
        name => $name || "Stream " . ($i + 1),
        protocol => $protocol,
        url => $url,
        key => $key,
        group_id => $group_id,
        input_id => $input_id,
        audio => $audio,
    });
}

if (!@{$data->{'groups'}}) {
    push(@{$data->{'groups'}}, { id => restreamconf_default_group_id(), enabled => 1, name => 'Default group' });
}
my $fallback_group = $data->{'groups'}->[0]->{'id'};
foreach my $stream (@{$data->{'streams'}}) {
    $stream->{'group_id'} ||= $fallback_group;
}

# Incoming listeners must not use the local ports reserved for stunnel4 tunnels.
my @tunnel_ports = restreamconf_enabled_rtmps_local_ports($data);
if (@tunnel_ports) {
    my %tunnel_ports = map { $_ => 1 } @tunnel_ports;
    foreach my $input (@{$data->{'inputs'}}) {
        &error(&restreamconf_text('err_input_port_tunnel', $input->{'incoming_port'}, &html_escape($input->{'name'}), join(', ', @tunnel_ports)))
            if ($tunnel_ports{$input->{'incoming_port'}});
    }
}

restreamconf_write_config($data);

# Apply (or just regenerate the files), remember the outcome and go back to
# the configuration page, which shows it in a banner.
my $applied = defined($in{'apply'}) ? 1 : 0;
my @messages;
if ($applied) {
    @messages = restreamconf_apply_services($data);
}
else {
    restreamconf_write_service_files($data);
}
restreamconf_save_result($applied, @messages);

&redirect("index.cgi?saved=1");
