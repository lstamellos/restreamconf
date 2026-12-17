# restreamconf-lib.pl - helpers for the Virtualmin/Webmin restream module.

BEGIN { push(@INC, '..'); };
use WebminCore;
use Sys::Hostname qw(hostname);
use File::Basename ();

init_config();
our $module_config_directory ||= $config_directory;
our $DEFAULT_INCOMING_PORT = 1935;
our $DEFAULT_INCOMING_HOST = hostname() || 'localhost';

sub restreamconf_read_module_file {
    # Read a static asset (CSS/JS) shipped with the module so it can be
    # printed inline; Webmin themes load pages over AJAX.
    my ($file) = @_;
    return '' if (!defined($file) || $file !~ /^[A-Za-z0-9_.-]+$/);
    my $dir = $module_root_directory || '.';
    open(my $fh, '<', "$dir/$file") || open($fh, '<', "./$file") || return '';
    my $content = do { local $/; <$fh> };
    close($fh);
    return $content;
}

sub restreamconf_js_text {
    # Strings used by restreamconf.js, taken from the js_* language keys.
    require JSON::PP;
    my %js;
    foreach my $key (keys(%text)) {
        next if ($key !~ /^js_(.+)$/);
        $js{$1} = $text{$key};
    }
    my $json = JSON::PP->new->canonical(1)->encode(\%js);
    $json =~ s/</\\u003c/g;
    return $json;
}

sub restreamconf_presets {
    # Well-known ingest URLs; the user only needs to paste the stream key.
    return (
        { id => 'youtube', label => 'YouTube', url => 'rtmp://a.rtmp.youtube.com/live2' },
        { id => 'youtube_rtmps', label => 'YouTube (RTMPS)', url => 'rtmps://a.rtmps.youtube.com:443/live2' },
        { id => 'facebook', label => 'Facebook Live', url => 'rtmps://live-api-s.facebook.com:443/rtmp/' },
        { id => 'twitch', label => 'Twitch', url => 'rtmp://live.twitch.tv/app' },
        { id => 'kick', label => 'Kick', url => 'rtmps://fa723fc1b171.global-contribute.live-video.net:443/app/' },
        { id => 'icecast', label => $text{'preset_icecast'} || 'Icecast (audio only)', url => 'icecast://' },
    );
}

sub restreamconf_preset_for_url {
    my ($url) = @_;
    return '' if (!defined($url) || $url eq '');
    return 'icecast' if (restreamconf_is_icecast_url($url));
    (my $clean = $url) =~ s/\/+$//;
    foreach my $preset (restreamconf_presets()) {
        (my $preset_url = $preset->{'url'}) =~ s/\/+$//;
        return $preset->{'id'} if (lc($clean) eq lc($preset_url));
    }
    return '';
}

sub restreamconf_result_path {
    return ($module_config_directory || $config_directory || '/tmp') . '/last_result';
}

sub restreamconf_save_result {
    # Remember what the last save/apply did, for the banner on index.cgi.
    my ($applied, @messages) = @_;
    my $action = ($applied && $applied =~ /^(start|stop|restart|deps)$/) ? $applied : '';
    my $path = restreamconf_result_path();
    open(my $fh, '>', $path) || return;
    print $fh "time=" . time() . "\n";
    print $fh "applied=" . ($applied ? 1 : 0) . "\n";
    print $fh "action=$action\n" if ($action);
    print $fh "message=" . restreamconf_escape($_) . "\n" foreach (@messages);
    close($fh);
    chmod(0600, $path);
}

sub restreamconf_load_result {
    my $path = restreamconf_result_path();
    open(my $fh, '<', $path) || return undef;
    my $result = { messages => [] };
    while (my $line = <$fh>) {
        chomp($line);
        if ($line =~ /^(time|applied)=(\d+)$/) { $result->{$1} = $2; }
        elsif ($line =~ /^action=(start|stop|restart)$/) { $result->{'action'} = $1; }
        elsif ($line =~ /^message=(.*)$/) { push(@{$result->{'messages'}}, restreamconf_unescape($1)); }
    }
    close($fh);
    return $result;
}

sub restreamconf_message_failed {
    my ($message) = @_;
    # Failure messages are stored with a leading '!'.
    return ($message =~ /^!/) ? 1 : 0;
}

sub restreamconf_config_path {
    return $config{'streams_file'} || "$module_config_directory/streams.conf";
}

sub restreamconf_default_group_id {
    return 'default';
}

sub restreamconf_default_input_id {
    return 'input_default';
}

sub restreamconf_default_input {
    return {
        id => restreamconf_default_input_id(),
        name => 'Default input',
        incoming_host => $config{'incoming_host'} || $DEFAULT_INCOMING_HOST,
        incoming_port => $DEFAULT_INCOMING_PORT,
    };
}

sub restreamconf_default_config {
    my $input = restreamconf_default_input();
    return {
        incoming_host => $input->{'incoming_host'},
        incoming_port => $input->{'incoming_port'},
        inputs => [ $input ],
        groups => [ { id => restreamconf_default_group_id(), enabled => 1, name => 'Default group' } ],
        streams => [],
    };
}

sub restreamconf_new_id {
    my ($prefix, $index) = @_;
    $prefix ||= 'item';
    $index = 0 if (!defined($index));
    return $prefix . '_' . time() . '_' . int($index);
}

sub restreamconf_escape {
    my ($value) = @_;
    $value = '' if (!defined($value));
    $value =~ s/([^A-Za-z0-9\-_.~])/sprintf('%%%02X', ord($1))/eg;
    return $value;
}

sub restreamconf_unescape {
    my ($value) = @_;
    $value = '' if (!defined($value));
    $value =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/eg;
    return $value;
}

sub restreamconf_normalize_inputs {
    my ($data) = @_;
    $data->{'inputs'} ||= [];

    my %seen;
    my %ports;
    my @inputs;
    foreach my $input (@{$data->{'inputs'}}) {
        my $id = $input->{'id'} || restreamconf_default_input_id();
        $id =~ s/[^A-Za-z0-9_.-]/_/g;
        next if ($seen{$id});
        my $port = int($input->{'incoming_port'} || $input->{'port'} || 0);
        next if (!restreamconf_valid_port($port) || $ports{$port});
        push(@inputs, {
            id => $id,
            name => $input->{'name'} || 'Input ' . (scalar(@inputs) + 1),
            incoming_host => $input->{'incoming_host'} || $data->{'incoming_host'} || $config{'incoming_host'} || $DEFAULT_INCOMING_HOST,
            incoming_port => $port,
        });
        $seen{$id} = 1;
        $ports{$port} = 1;
    }

    if (!@inputs) {
        my $input = restreamconf_default_input();
        $input->{'incoming_host'} = $data->{'incoming_host'} || $input->{'incoming_host'};
        $input->{'incoming_port'} = int($data->{'incoming_port'} || $input->{'incoming_port'});
        push(@inputs, $input);
        $seen{$input->{'id'}} = 1;
    }

    my $fallback_input = $inputs[0]->{'id'};
    foreach my $stream (@{$data->{'streams'} || []}) {
        my $input_id = $stream->{'input_id'} || $fallback_input;
        $stream->{'input_id'} = $seen{$input_id} ? $input_id : $fallback_input;
    }

    $data->{'inputs'} = \@inputs;
    $data->{'incoming_host'} = $inputs[0]->{'incoming_host'};
    $data->{'incoming_port'} = $inputs[0]->{'incoming_port'};
    return $data;
}

sub restreamconf_inputs_by_id {
    my ($data) = @_;
    my %inputs;
    foreach my $input (@{$data->{'inputs'} || []}) {
        $inputs{$input->{'id'}} = $input if ($input->{'id'});
    }
    return %inputs;
}

sub restreamconf_stream_input {
    my ($data, $stream) = @_;
    my %inputs = restreamconf_inputs_by_id($data);
    return $inputs{$stream->{'input_id'}} || ($data->{'inputs'} || [])->[0] || restreamconf_default_input();
}

sub restreamconf_normalize_groups {
    my ($data) = @_;
    $data->{'groups'} ||= [];
    $data->{'streams'} ||= [];

    my %seen;
    my @groups;
    foreach my $group (@{$data->{'groups'}}) {
        my $id = $group->{'id'} || restreamconf_default_group_id();
        next if ($seen{$id});
        push(@groups, {
            id => $id,
            enabled => $group->{'enabled'} ? 1 : 0,
            name => $group->{'name'} || 'Default group',
        });
        $seen{$id} = 1;
    }

    if (!@groups) {
        push(@groups, { id => restreamconf_default_group_id(), enabled => 1, name => 'Default group' });
        $seen{restreamconf_default_group_id()} = 1;
    }

    my $fallback_group = $groups[0]->{'id'};
    foreach my $stream (@{$data->{'streams'}}) {
        my $group_id = $stream->{'group_id'} || $fallback_group;
        if (!$seen{$group_id}) {
            push(@groups, { id => $group_id, enabled => 1, name => 'Group' });
            $seen{$group_id} = 1;
        }
        $stream->{'group_id'} = $group_id;
    }

    $data->{'groups'} = \@groups;
    return $data;
}

sub restreamconf_groups_by_id {
    my ($data) = @_;
    my %groups;
    foreach my $group (@{$data->{'groups'} || []}) {
        $groups{$group->{'id'}} = $group if ($group->{'id'});
    }
    return %groups;
}

sub restreamconf_stream_group {
    my ($data, $stream) = @_;
    my %groups = restreamconf_groups_by_id($data);
    return $groups{$stream->{'group_id'}} || ($data->{'groups'} || [])->[0] || { enabled => 1, name => 'Default group' };
}

sub restreamconf_stream_active {
    my ($data, $stream) = @_;
    my $group = restreamconf_stream_group($data, $stream);
    return ($group->{'enabled'} && $stream->{'enabled'} && $stream->{'url'}) ? 1 : 0;
}


sub restreamconf_read_config {
    my $path = restreamconf_config_path();
    my $data = restreamconf_default_config();
    $data->{'groups'} = [];
    $data->{'inputs'} = [];
    return restreamconf_normalize_groups(restreamconf_normalize_inputs($data)) if (!-r $path);

    open(my $fh, '<', $path) || return restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
    while (my $line = <$fh>) {
        chomp($line);
        next if ($line =~ /^\s*#/ || $line =~ /^\s*$/);
        if ($line =~ /^incoming_host=(.*)$/) {
            my $host = restreamconf_unescape($1);
            $data->{'incoming_host'} = $host if ($host ne '');
        }
        elsif ($line =~ /^incoming_port=(\d+)$/) {
            $data->{'incoming_port'} = $1;
        }
        elsif ($line =~ /^input=(.*)$/) {
            my @parts = split(/\|/, $1, -1);
            next if (@parts < 4);
            push(@{$data->{'inputs'}}, {
                id => restreamconf_unescape($parts[0]),
                name => restreamconf_unescape($parts[1]),
                incoming_host => restreamconf_unescape($parts[2]),
                incoming_port => $parts[3],
            });
        }
        elsif ($line =~ /^group=(.*)$/) {
            my @parts = split(/\|/, $1, -1);
            next if (@parts < 3);
            push(@{$data->{'groups'}}, {
                id => restreamconf_unescape($parts[0]),
                enabled => $parts[1] ? 1 : 0,
                name => restreamconf_unescape($parts[2]),
            });
        }
        elsif ($line =~ /^stream=(.*)$/) {
            my @parts = split(/\|/, $1, -1);
            next if (@parts < 6);
            push(@{$data->{'streams'}}, {
                id => restreamconf_unescape($parts[0]),
                enabled => $parts[1] ? 1 : 0,
                name => restreamconf_unescape($parts[2]),
                protocol => lc(restreamconf_unescape($parts[3]) || 'rtmp'),
                url => restreamconf_unescape($parts[4]),
                key => restreamconf_unescape($parts[5]),
                group_id => restreamconf_unescape($parts[6] || ''),
                input_id => restreamconf_unescape($parts[7] || ''),
                audio => restreamconf_unescape($parts[8] || ''),
            });
        }
    }
    close($fh);
    return restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
}

sub restreamconf_write_config {
    my ($data) = @_;
    my $path = restreamconf_config_path();
    my ($dir) = $path =~ /^(.*)\/[^\/]+$/;
    make_dir($dir, 0700, 1) if ($dir && !-d $dir);

    $data = restreamconf_normalize_groups(restreamconf_normalize_inputs($data));

    my $old_umask = umask(077);
    open(my $fh, '>', $path) || do { umask($old_umask); &error("Failed to write $path: $!"); };
    umask($old_umask);
    chmod(0600, $path);
    print $fh "# Managed by Webmin/Virtualmin Restream Configuration.\n";
    print $fh "incoming_host=" . restreamconf_escape($data->{'incoming_host'} || $config{'incoming_host'} || $DEFAULT_INCOMING_HOST) . "\n";
    print $fh "incoming_port=" . int($data->{'incoming_port'} || $DEFAULT_INCOMING_PORT) . "\n";
    foreach my $input (@{$data->{'inputs'} || []}) {
        print $fh join('|',
            'input=' . restreamconf_escape($input->{'id'}),
            restreamconf_escape($input->{'name'}),
            restreamconf_escape($input->{'incoming_host'}),
            int($input->{'incoming_port'}),
        ) . "\n";
    }
    foreach my $group (@{$data->{'groups'} || []}) {
        print $fh join('|',
            'group=' . restreamconf_escape($group->{'id'}),
            $group->{'enabled'} ? 1 : 0,
            restreamconf_escape($group->{'name'}),
        ) . "\n";
    }
    foreach my $stream (@{$data->{'streams'} || []}) {
        print $fh join('|',
            'stream=' . restreamconf_escape($stream->{'id'}),
            $stream->{'enabled'} ? 1 : 0,
            restreamconf_escape($stream->{'name'}),
            restreamconf_escape($stream->{'protocol'} || 'rtmp'),
            restreamconf_escape($stream->{'url'}),
            restreamconf_escape($stream->{'key'}),
            restreamconf_escape($stream->{'group_id'} || restreamconf_default_group_id()),
            restreamconf_escape($stream->{'input_id'} || restreamconf_default_input_id()),
            restreamconf_escape($stream->{'audio'} || ''),
        ) . "\n";
    }
    close($fh);
    chmod(0600, $path);
}

sub restreamconf_valid_port {
    my ($port) = @_;
    return (defined($port) && $port =~ /^\d+$/ && $port >= 1 && $port <= 65535);
}

sub restreamconf_valid_host {
    my ($host) = @_;
    return (defined($host) && $host =~ /^[A-Za-z0-9_.-]+$/);
}

sub restreamconf_valid_application {
    my ($app) = @_;
    return (defined($app) && $app =~ /^[A-Za-z0-9_-]+$/);
}

sub restreamconf_application {
    my $app = $config{'application'} || 'live';
    return restreamconf_valid_application($app) ? $app : 'live';
}

sub restreamconf_valid_service_name {
    my ($service) = @_;
    return (defined($service) && $service =~ /^[A-Za-z0-9_.@:-]+$/);
}

sub restreamconf_safe_service_name {
    my ($service, $default) = @_;
    return restreamconf_valid_service_name($service) ? $service : $default;
}

sub restreamconf_safe_local_host {
    my $host = $config{'local_rtmp_host'} || '127.0.0.1';
    return ($host =~ /^[A-Za-z0-9_.:-]+$/) ? $host : '127.0.0.1';
}

sub restreamconf_incoming_endpoint {
    my ($data, $input) = @_;
    $input ||= ($data->{'inputs'} || [])->[0] || restreamconf_default_input();
    my $host = $input->{'incoming_host'} || $data->{'incoming_host'} || $config{'incoming_host'} || $DEFAULT_INCOMING_HOST;
    my $port = int($input->{'incoming_port'} || $data->{'incoming_port'} || $DEFAULT_INCOMING_PORT);
    my $app = restreamconf_application();
    return "rtmp://$host:$port/$app";
}

sub restreamconf_normalize_stream_url {
    my ($url, $key) = @_;
    $url =~ s/^\s+|\s+$//g;
    $key =~ s/^\s+|\s+$//g if (defined($key));
    return $url if (!defined($key) || $key eq '');
    return $url if ($url =~ /\/\Q$key\E$/);
    $url =~ s/\/$//;
    return "$url/$key";
}

sub restreamconf_parse_rtmp_url {
    my ($url) = @_;
    if ($url !~ m!^(rtmps?)://([^/:/]+)(?::(\d+))?(/.*)?$!i) {
        return undef;
    }
    return {
        protocol => lc($1),
        host => $2,
        port => $3 || (lc($1) eq 'rtmps' ? 443 : 1935),
        path => $4 || '/',
    };
}

sub restreamconf_audio_formats {
    # Audio sent to Icecast destinations: [ id, label ]. The first is the default.
    return (
        [ 'mp3_128', 'MP3 128 kbps' ],
        [ 'mp3_192', 'MP3 192 kbps' ],
        [ 'mp3_320', 'MP3 320 kbps' ],
        [ 'aac_copy', $text{'audio_aac_copy'} || 'AAC (no re-encoding)' ],
        [ 'aac_128', 'AAC 128 kbps' ],
        [ 'opus_96', 'Opus 96 kbps (Ogg)' ],
        [ 'vorbis_128', 'Vorbis 128 kbps (Ogg)' ],
    );
}

sub restreamconf_valid_audio_format {
    my ($format) = @_;
    return 0 if (!defined($format));
    return scalar(grep { $_->[0] eq $format } restreamconf_audio_formats()) ? 1 : 0;
}

sub restreamconf_is_icecast_url {
    my ($url) = @_;
    return (defined($url) && $url =~ /^\s*icecasts?:\/\//i) ? 1 : 0;
}

sub restreamconf_parse_icecast_url {
    # icecast://[user@]host[:port]/mount, or icecasts:// for TLS. The source
    # password is kept in the stream key field, never in the URL.
    my ($url) = @_;
    return undef if (!defined($url));
    $url =~ s/^\s+|\s+$//g;
    return undef if ($url !~ m!^(icecasts?)://(?:([A-Za-z0-9_.-]+)@)?([A-Za-z0-9_.-]+)(?::(\d+))?(/[A-Za-z0-9_.~/-]*[A-Za-z0-9_~-][A-Za-z0-9_.~/-]*)$!i);
    my $tls = lc($1) eq 'icecasts' ? 1 : 0;
    return {
        protocol => lc($1),
        tls => $tls,
        user => $2 || 'source',
        host => $3,
        port => defined($4) ? int($4) : ($tls ? 443 : 8000),
        mount => $5,
    };
}

sub restreamconf_icecast_dir {
    return restreamconf_safe_path($config{'icecast_dir'}, '/var/lib/restreamconf/icecast');
}

sub restreamconf_ffmpeg_path {
    my $path = restreamconf_safe_path($config{'ffmpeg_path'}, '');
    return ($path && -x $path) ? $path : restreamconf_find_command('ffmpeg');
}

sub restreamconf_icecast_script {
    my $dir = $module_root_directory || '.';
    $dir = Cwd::abs_path($dir) if ($dir !~ /^\//) && eval { require Cwd; 1 };
    return "$dir/icecast-push.pl";
}

sub restreamconf_worker_account {
    # The nginx worker (and so the Icecast sender it starts) runs as this
    # user; it must be able to read the destination settings files.
    my $user = $config{'worker_user'} || 'nobody';
    return () if ($user !~ /^[A-Za-z0-9_.-]+$/);
    my @pw = getpwnam($user);
    return () if (!@pw);
    my $group = getgrgid($pw[3]);
    return () if (!defined($group) || $group !~ /^[A-Za-z0-9_.-]+$/);
    return ($user, $pw[2], $pw[3], $group);
}

sub restreamconf_icecast_streams {
    # Enabled Icecast destinations: [ stream, parsed URL ].
    my ($data) = @_;
    my @streams;
    foreach my $stream (@{$data->{'streams'} || []}) {
        next if (!restreamconf_stream_active($data, $stream));
        next if (!restreamconf_is_icecast_url($stream->{'url'}));
        my $parsed = restreamconf_parse_icecast_url($stream->{'url'});
        push(@streams, [ $stream, $parsed ]) if ($parsed);
    }
    return @streams;
}

sub restreamconf_icecast_file {
    my ($stream, $suffix) = @_;
    my $id = $stream->{'id'} || 'stream';
    $id =~ s/[^A-Za-z0-9_.-]/_/g;
    return restreamconf_icecast_dir() . "/$id.$suffix";
}

sub restreamconf_write_icecast_files {
    # One settings file per enabled Icecast destination, readable by the
    # nginx worker group only. Files of removed destinations are deleted.
    my ($data) = @_;
    my $dir = restreamconf_icecast_dir();
    my @streams = restreamconf_icecast_streams($data);
    my (undef, undef, $gid) = restreamconf_worker_account();
    if (@streams) {
        make_dir($dir, 0770, 1) if (!-d $dir);
        chown(0, $gid, $dir) if (defined($gid));
        chmod(0770, $dir);
    }
    return if (!-d $dir);
    my %keep;
    my $ffmpeg = restreamconf_ffmpeg_path() || 'ffmpeg';
    my $verify = (defined($config{'icecast_tls_verify'}) && $config{'icecast_tls_verify'} =~ /^(0|no|false)$/i) ? 0 : 1;
    foreach my $entry (@streams) {
        my ($stream, $parsed) = @{$entry};
        my $path = restreamconf_icecast_file($stream, 'conf');
        my %settings = (
            host => $parsed->{'host'}, port => $parsed->{'port'}, mount => $parsed->{'mount'},
            tls => $parsed->{'tls'}, tls_verify => $verify, user => $parsed->{'user'},
            password => $stream->{'key'}, format => restreamconf_valid_audio_format($stream->{'audio'}) ? $stream->{'audio'} : 'mp3_128',
            name => $stream->{'name'}, ffmpeg => $ffmpeg,
            status => restreamconf_icecast_file($stream, 'status'), log => restreamconf_icecast_file($stream, 'log'),
        );
        my $old_umask = umask(027);
        if (open(my $fh, '>', $path)) {
            print $fh "# Managed by Webmin/Virtualmin Restream Configuration.\n";
            print $fh "$_=" . restreamconf_escape($settings{$_}) . "\n" foreach (sort(keys(%settings)));
            close($fh);
            chown(0, $gid, $path) if (defined($gid));
            chmod(0640, $path);
        }
        umask($old_umask);
        $keep{$path} = 1;
    }
    opendir(my $dh, $dir) || return;
    foreach my $file (readdir($dh)) {
        next if ($file !~ /^([A-Za-z0-9_.-]+)\.conf$/);
        my $path = "$dir/$file";
        next if ($keep{$path});
        restreamconf_remove_generated_file($path);
    }
    closedir($dh);
}

sub restreamconf_icecast_state {
    # What the sender last reported for a destination.
    my ($stream) = @_;
    my %status;
    if (open(my $fh, '<', restreamconf_icecast_file($stream, 'status'))) {
        while (my $line = <$fh>) {
            chomp($line);
            $status{$1} = $2 if ($line =~ /^(state|pid|time|message)=(.*)$/);
        }
        close($fh);
    }
    my $state = $status{'state'} || 'idle';
    my $alive = ($status{'pid'} && $status{'pid'} =~ /^\d+$/ && kill(0, $status{'pid'})) ? 1 : 0;
    $state = 'idle' if ($state eq 'stopped' || ($state eq 'connected' && !$alive));
    # An error is only current while the sender is (re)trying.
    $state = 'idle' if ($state eq 'error' && !$alive && time() - ($status{'time'} || 0) > 90);
    return { state => $state, since => int($status{'time'} || 0), message => $status{'message'} || '' };
}

sub restreamconf_icecast_listeners {
    # Listener count of a mountpoint, from the server's public status page.
    # Returns undef when the server does not publish it. Cached for 15 s.
    my ($parsed) = @_;
    my $scheme = $parsed->{'tls'} ? 'https' : 'http';
    my $key = "$parsed->{host}_$parsed->{port}";
    $key =~ s/[^A-Za-z0-9_.-]/_/g;
    my $cache = restreamconf_icecast_dir() . "/listeners-$key.json";
    require JSON::PP;
    my $json;
    if (-r $cache && time() - (stat($cache))[9] < 15 && open(my $fh, '<', $cache)) {
        $json = do { local $/; <$fh> };
        close($fh);
    }
    else {
        require HTTP::Tiny;
        my $response = HTTP::Tiny->new(timeout => 3, agent => 'restreamconf (Webmin)', verify_SSL => 0)
            ->get("$scheme://$parsed->{host}:$parsed->{port}/status-json.xsl");
        $json = $response->{'success'} ? $response->{'content'} : '';
        if (-d restreamconf_icecast_dir() && open(my $fh, '>', $cache)) {
            print $fh $json;
            close($fh);
        }
    }
    return undef if (!$json);
    my $decoded = eval { JSON::PP->new->relaxed(1)->decode($json) };
    return undef if (!$decoded || ref($decoded) ne 'HASH' || ref($decoded->{'icestats'}) ne 'HASH');
    my $sources = $decoded->{'icestats'}->{'source'};
    $sources = [ $sources ] if (ref($sources) eq 'HASH');
    return undef if (ref($sources) ne 'ARRAY');
    foreach my $source (@{$sources}) {
        next if (ref($source) ne 'HASH' || !$source->{'listenurl'});
        my ($path) = $source->{'listenurl'} =~ m!^\w+://[^/]+(/.*)$!;
        return int($source->{'listeners'} || 0) if (defined($path) && $path eq $parsed->{'mount'});
    }
    return undef;
}

sub restreamconf_stream_local_port {
    my ($index) = @_;
    my $base_port = int($config{'local_rtmps_base_port'} || 19350);
    # Migrate older module installs that still have the previous default saved.
    $base_port = 19350 if ($base_port == 31935);
    return $base_port + int($index);
}

sub restreamconf_enabled_rtmps_streams {
    my ($data) = @_;
    $data = restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
    my @streams;
    foreach my $input (@{$data->{'inputs'} || []}) {
        my $input_id = $input->{'id'} || restreamconf_default_input_id();
        foreach my $stream (@{$data->{'streams'} || []}) {
            next if (!restreamconf_stream_active($data, $stream));
            next if (($stream->{'input_id'} || restreamconf_default_input_id()) ne $input_id);
            my $url = restreamconf_normalize_stream_url($stream->{'url'}, $stream->{'key'});
            my $parsed = restreamconf_parse_rtmp_url($url);
            next if (!$parsed || $parsed->{'protocol'} ne 'rtmps');
            push(@streams, [ $stream, $parsed ]);
        }
    }
    return @streams;
}

sub restreamconf_remove_generated_file {
    my ($path) = @_;
    return 0 if (!$path || !-f $path);
    open(my $fh, '<', $path) || return 0;
    my $first = <$fh> || '';
    close($fh);
    return 0 if ($first !~ /^# Managed by Webmin\/Virtualmin Restream Configuration\./);
    unlink($path);
    return 1;
}

sub restreamconf_ipv6_available {
    open(my $fh, '<', '/proc/net/if_inet6') || return 0;
    my $line = <$fh>;
    close($fh);
    return defined($line) ? 1 : 0;
}

sub restreamconf_nginx_listen_directives {
    my ($port) = @_;
    my @directives = ("        listen 0.0.0.0:$port;\n");
    # Skip the IPv6 listener when the kernel has IPv6 disabled, otherwise nginx
    # fails to start with "Address family not supported by protocol".
    if ((!defined($config{'listen_ipv6'}) || $config{'listen_ipv6'} !~ /^(0|no|false)$/i) && restreamconf_ipv6_available()) {
        push(@directives, "        listen [::]:$port ipv6only=on;\n");
    }
    return join('', @directives);
}

sub restreamconf_isolated_nginx {
    # Restreaming must never share, rewrite, or restart the host web nginx.
    # Keep this as a function for compatibility with older callers/config keys,
    # but always run the module-owned RTMP nginx master in isolated mode.
    return 1;
}

sub restreamconf_safe_path {
    my ($value, $default) = @_;
    return ($value && $value =~ m!^[A-Za-z0-9_./-]+$!) ? $value : $default;
}

sub restreamconf_nginx_pid_path {
    return restreamconf_safe_path($config{'nginx_pid'}, '/run/restreamconf-nginx.pid');
}

sub restreamconf_nginx_prefix {
    return restreamconf_safe_path($config{'nginx_prefix'}, '/var/lib/restreamconf/nginx');
}

sub restreamconf_nginx_error_log {
    return restreamconf_safe_path($config{'nginx_error_log'}, '/var/log/restreamconf/nginx-error.log');
}

sub restreamconf_nginx_command_args {
    my ($nginx_path) = @_;
    return ('-p', restreamconf_nginx_prefix() . '/', '-c', $nginx_path);
}

sub restreamconf_nginx_conf {
    my ($data) = @_;
    $data = restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
    my $app = restreamconf_application();
    my $local_host = restreamconf_safe_local_host();
    my $rtmps_index = 0;
    my $isolated = restreamconf_isolated_nginx();
    my $conf = "# Managed by Webmin/Virtualmin Restream Configuration.\n";
    # Icecast destinations need ffmpeg; without it they are left out (apply warns).
    my $icecast_ok = restreamconf_icecast_streams($data) && restreamconf_ffmpeg_path() ? 1 : 0;
    my ($worker_user, undef, undef, $worker_group) = restreamconf_worker_account();
    my $perl = restreamconf_find_command('perl') || '/usr/bin/perl';
    my $icecast_script = restreamconf_icecast_script();

    if ($isolated) {
        my $pid_path = restreamconf_nginx_pid_path();
        my $error_log = restreamconf_nginx_error_log();
        $conf .= "# Standalone RTMP-only nginx config. Do not include this file from the host web nginx config.\n" .
                 "# This keeps Virtualmin and other website nginx configuration files untouched.\n" .
                 "include /etc/nginx/modules-enabled/*.conf;\n" .
                 ($icecast_ok && $worker_user ? "user $worker_user $worker_group;\n" : '') .
                 "worker_processes 1;\n" .
                 "pid $pid_path;\n" .
                 "error_log $error_log warn;\n" .
                 "events {\n" .
                 "    worker_connections 1024;\n" .
                 "}\n\n";
    }
    else {
        $conf .= "# Include this file from nginx.conf at top level; it only defines the rtmp context.\n";
    }

    $conf .= "rtmp {\n";

    foreach my $input (@{$data->{'inputs'} || []}) {
        my $incoming_port = int($input->{'incoming_port'} || $DEFAULT_INCOMING_PORT);
        my $listen_directives = restreamconf_nginx_listen_directives($incoming_port);
        my $input_id = $input->{'id'} || restreamconf_default_input_id();
        my $input_label = $input->{'name'} || $input_id;
        $input_label =~ s/[\r\n#]/ /g;
        $conf .= "    server { # $input_label\n" .
                 $listen_directives .
                 "        chunk_size 4096;\n\n" .
                 "        application $app {\n" .
                 "            live on;\n" .
                 "            record off;\n";
        my $exec_lines = '';

        foreach my $stream (@{$data->{'streams'} || []}) {
            next if (!restreamconf_stream_active($data, $stream));
            next if (($stream->{'input_id'} || restreamconf_default_input_id()) ne $input_id);
            my $group = restreamconf_stream_group($data, $stream);
            my $label = ($group->{'name'} ? $group->{'name'} . ' / ' : '') . ($stream->{'name'} || $stream->{'id'} || 'stream');
            $label =~ s/[\r\n#]/ /g;
            if (restreamconf_is_icecast_url($stream->{'url'})) {
                # The audio goes out through ffmpeg; the settings file holds the
                # server and password, so neither appears here or in ps.
                next if (!$icecast_ok || !restreamconf_parse_icecast_url($stream->{'url'}));
                $exec_lines .= "            exec_push $perl $icecast_script " . restreamconf_icecast_file($stream, 'conf') .
                               " rtmp://127.0.0.1:$incoming_port/$app/\$name; # $label to Icecast\n";
                next;
            }
            my $url = restreamconf_normalize_stream_url($stream->{'url'}, $stream->{'key'});
            my $parsed = restreamconf_parse_rtmp_url($url);
            next if (!$parsed);
            if ($parsed->{'protocol'} eq 'rtmps') {
                my $local_port = restreamconf_stream_local_port($rtmps_index++);
                $conf .= "            push rtmp://$local_host:$local_port$parsed->{'path'}; # $label via stunnel4\n";
            }
            else {
                $conf .= "            push $url; # $label\n";
            }
        }

        # Stop the senders cleanly (and their ffmpeg) when the publisher leaves.
        $conf .= "            exec_kill_signal term;\n" . $exec_lines if ($exec_lines);
        $conf .= "        }\n" .
                 "    }\n";
    }

    $conf .= "}\n";

    # Local-only HTTP listener for live statistics (Monitoring tab).
    my $stat_port = restreamconf_stat_port();
    if ($stat_port) {
        $conf .= "\n# Live statistics for the Webmin module; listens on localhost only.\n" .
                 "http {\n" .
                 "    access_log off;\n" .
                 # Without these, nginx -t/start/reload as the worker user takes
                 # ownership of the host nginx temp dirs in /var/lib/nginx.
                 join('', map { "    ${_}_temp_path " . restreamconf_nginx_prefix() . "/${_}_temp;\n" }
                          qw(client_body proxy fastcgi uwsgi scgi)) .
                 "    server {\n" .
                 "        listen 127.0.0.1:$stat_port;\n" .
                 "        location /stat {\n" .
                 "            rtmp_stat all;\n" .
                 "            allow 127.0.0.1;\n" .
                 "            deny all;\n" .
                 "        }\n" .
                 "    }\n" .
                 "}\n";
    }
    return $conf;
}

sub restreamconf_stat_port {
    # 0 disables live statistics.
    my $port = defined($config{'stat_port'}) && $config{'stat_port'} ne '' ? $config{'stat_port'} : 18080;
    return restreamconf_valid_port($port) ? int($port) : 0;
}

sub restreamconf_fetch_stat_xml {
    my $port = restreamconf_stat_port();
    return (undef, 'disabled') if (!$port);
    require IO::Socket::INET;
    my $sock = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $port, Proto => 'tcp', Timeout => 3)
        || return (undef, 'not reachable');
    $sock->timeout(3) if ($sock->can('timeout'));
    print $sock "GET /stat HTTP/1.0\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n";
    my $response = '';
    local $SIG{'ALRM'} = sub { die "timeout\n" };
    eval {
        alarm(5);
        while (my $line = <$sock>) { $response .= $line; last if (length($response) > 4_000_000); }
        alarm(0);
    };
    alarm(0);
    close($sock);
    return (undef, 'timeout') if ($@);
    my ($head, $body) = split(/\r?\n\r?\n/, $response, 2);
    return (undef, 'bad response') if (!defined($head) || $head !~ /^HTTP\/\S+\s+200/);
    return ($body, undef);
}

sub restreamconf_xml_value {
    my ($xml, $tag) = @_;
    return ($xml =~ /<\Q$tag\E>([^<]*)<\/\Q$tag\E>/) ? $1 : undef;
}

sub restreamconf_live_status {
    # Parse nginx-rtmp's /stat XML into one entry per configured input
    # (server blocks are generated in input order).
    my ($data) = @_;
    $data = restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
    my $app = restreamconf_application();
    my ($xml, $error) = restreamconf_fetch_stat_xml();
    my $result = { available => $xml ? 1 : 0, error => $error, inputs => [] };
    my @servers = $xml ? ($xml =~ /<server>(.*?)<\/server>/gs) : ();
    my @inputs = @{$data->{'inputs'} || []};
    for (my $i = 0; $i < @inputs; $i++) {
        my $input = $inputs[$i];
        my $entry = { id => $input->{'id'}, name => $input->{'name'}, port => $input->{'incoming_port'}, streams => [] };
        my $server = $servers[$i] || '';
        foreach my $application ($server =~ /<application>(.*?)<\/application>/gs) {
            next if ((restreamconf_xml_value($application, 'name') || '') ne $app);
            foreach my $stream ($application =~ /<stream>(.*?)<\/stream>/gs) {
                my @clients = ($stream =~ /<client>(.*?)<\/client>/gs);
                my $publishing = grep { /<publishing\/>/ } @clients;
                my $video = ($stream =~ /<video>(.*?)<\/video>/s) ? $1 : '';
                my $audio = ($stream =~ /<audio>(.*?)<\/audio>/s) ? $1 : '';
                push(@{$entry->{'streams'}}, {
                    name => restreamconf_xml_value($stream, 'name'),
                    time_ms => int(restreamconf_xml_value($stream, 'time') || 0),
                    bw_in => int(restreamconf_xml_value($stream, 'bw_in') || 0),
                    bw_out => int(restreamconf_xml_value($stream, 'bw_out') || 0),
                    bytes_in => int(restreamconf_xml_value($stream, 'bytes_in') || 0),
                    publishing => ($publishing || $stream =~ /<publishing\/>/) ? 1 : 0,
                    clients => int(restreamconf_xml_value($stream, 'nclients') || scalar(@clients)),
                    width => int(restreamconf_xml_value($video, 'width') || 0),
                    height => int(restreamconf_xml_value($video, 'height') || 0),
                    fps => restreamconf_xml_value($video, 'frame_rate') || '',
                    video_codec => restreamconf_xml_value($video, 'codec') || '',
                    audio_codec => restreamconf_xml_value($audio, 'codec') || '',
                });
            }
        }
        my $pushes = 0;
        foreach my $stream (@{$data->{'streams'} || []}) {
            $pushes++ if (restreamconf_stream_active($data, $stream) && ($stream->{'input_id'} || '') eq $input->{'id'});
        }
        $entry->{'pushes'} = $pushes;
        push(@{$result->{'inputs'}}, $entry);
    }
    # Icecast destinations report their own connection state.
    $result->{'destinations'} = [];
    foreach my $entry (restreamconf_icecast_streams($data)) {
        my ($stream, $parsed) = @{$entry};
        my $state = restreamconf_icecast_state($stream);
        $state->{'id'} = $stream->{'id'};
        $state->{'message'} = restreamconf_mask_keys_in_text($data, $state->{'message'});
        $state->{'listeners'} = restreamconf_icecast_listeners($parsed) if ($state->{'state'} eq 'connected');
        push(@{$result->{'destinations'}}, $state);
    }
    $result->{'running'} = restreamconf_nginx_running_pid() ? 1 : 0;
    return $result;
}

sub restreamconf_stunnel_conf {
    my ($data) = @_;
    my $local_host = restreamconf_safe_local_host();
    my $rtmps_index = 0;
    my @rtmps_streams = restreamconf_enabled_rtmps_streams($data);
    return undef if (!@rtmps_streams);

    my $conf = "# Managed by Webmin/Virtualmin Restream Configuration.\n" .
               "# Do not set a pid file in this included snippet; the Debian/Ubuntu\n" .
               "# stunnel4 service owns the top-level daemon pid file.\n" .
               "foreground = no\n\n";

    foreach my $entry (@rtmps_streams) {
        my ($stream, $parsed) = @{$entry};
        my $local_port = restreamconf_stream_local_port($rtmps_index++);
        my $service = $stream->{'id'} || 'rtmps';
        $service =~ s/[^A-Za-z0-9_-]/_/g;
        # Section names must be unique, so suffix them with the local port.
        $service .= '_' . $local_port;
        $conf .= "[$service]\n" .
                 "client = yes\n" .
                 "accept = $local_host:$local_port\n" .
                 "connect = $parsed->{'host'}:$parsed->{'port'}\n" .
                 "sni = $parsed->{'host'}\n" .
                 "verifyChain = no\n\n";
    }
    return $conf;
}


sub restreamconf_stunnel_config_path {
    my $legacy_stunnel_path = '/etc/stunnel/restreamconf.conf';
    my $stunnel_path = $config{'stunnel_conf'} || '/etc/stunnel/conf.d/restreamconf.conf';

    # Older module installs wrote a top-level file under /etc/stunnel.
    # Ubuntu/Debian stunnel4 also starts every top-level *.conf separately,
    # so place the default module snippet under conf.d instead.
    return '/etc/stunnel/conf.d/restreamconf.conf' if ($stunnel_path eq $legacy_stunnel_path);
    return $stunnel_path;
}


sub restreamconf_nginx_main_conf_path {
    return $config{'nginx_main_conf'} || '/etc/nginx/nginx.conf';
}

sub restreamconf_manage_nginx_include {
    # Kept for compatibility with saved module configs. It is intentionally
    # disabled so this module never writes to the host web nginx config.
    return 0;
}

sub restreamconf_remove_nginx_include {
    # Deprecated no-op: do not rewrite /etc/nginx/nginx.conf or any host nginx
    # configuration. Legacy includes are neutralized with a module-owned no-op
    # file instead.
    return 0;
}

sub restreamconf_ensure_nginx_include {
    # Deprecated no-op: restreaming is always served by the isolated RTMP nginx
    # master, never by adding an include to the host web nginx config.
    return 0;
}

sub restreamconf_nginx_modules_dir {
    my ($code, $out) = restreamconf_command_output('nginx', '-V');
    if (!$code || $out) {
        return $1 if ($out =~ /--modules-path=(\S+)/ && -d $1);
        if ($out =~ /--prefix=(\S+)/) {
            my $dir = "$1/modules";
            return $dir if (-d $dir);
        }
    }
    foreach my $dir ('/usr/lib/nginx/modules', '/usr/share/nginx/modules', '/usr/lib64/nginx/modules') {
        return $dir if (-d $dir);
    }
    return undef;
}

sub restreamconf_link_nginx_modules {
    # Debian/Ubuntu modules-enabled snippets use relative paths such as
    # "load_module modules/ngx_rtmp_module.so;", which nginx resolves against
    # the -p prefix. Point <prefix>/modules at the real modules directory so
    # the isolated master can load libnginx-mod-rtmp.
    my ($prefix) = @_;
    return if (!$prefix || !-d $prefix);
    my $link = "$prefix/modules";
    return if (-e $link && !-l $link);
    my $target = restreamconf_nginx_modules_dir();
    return if (!$target);
    return if (-l $link && readlink($link) eq $target);
    unlink($link) if (-l $link);
    symlink($target, $link);
}

sub restreamconf_write_service_files {
    my ($data) = @_;
    my $nginx_path = $config{'nginx_conf'} || '/etc/nginx/restreamconf/nginx.conf';
    my $stunnel_path = restreamconf_stunnel_config_path();
    my $legacy_stunnel_path = '/etc/stunnel/restreamconf.conf';

    my ($nginx_dir) = $nginx_path =~ /^(.*)\/[^\/]+$/;
    make_dir($nginx_dir, 0755, 1) if ($nginx_dir && !-d $nginx_dir);
    my $nginx_prefix = restreamconf_nginx_prefix();
    my ($error_log_dir) = restreamconf_nginx_error_log() =~ /^(.*)\/[^\/]+$/;
    make_dir($nginx_prefix, 0755, 1) if ($nginx_prefix && !-d $nginx_prefix);
    restreamconf_link_nginx_modules($nginx_prefix);
    make_dir($error_log_dir, 0755, 1) if ($error_log_dir && !-d $error_log_dir);

    open(my $nginx, '>', $nginx_path) || &error("Failed to write $nginx_path: $!");
    print $nginx restreamconf_nginx_conf($data);
    close($nginx);

    # Older releases generated a top-level RTMP include at this path. Leave a
    # harmless no-op file behind instead of editing /etc/nginx/nginx.conf; this
    # avoids breaking a host nginx config that still has the legacy include.
    my $legacy_nginx_path = '/etc/nginx/restreamconf/rtmp.conf';
    if ($nginx_path ne $legacy_nginx_path) {
        my ($legacy_nginx_dir) = $legacy_nginx_path =~ /^(.*)\/[^\/]+$/;
        make_dir($legacy_nginx_dir, 0755, 1) if ($legacy_nginx_dir && !-d $legacy_nginx_dir);
        open(my $legacy_nginx, '>', $legacy_nginx_path) || &error("Failed to write $legacy_nginx_path: $!");
        print $legacy_nginx "# Managed by Webmin/Virtualmin Restream Configuration.\n";
        print $legacy_nginx "# Legacy no-op include: restreaming now runs in isolated nginx.\n";
        close($legacy_nginx);
    }

    restreamconf_write_icecast_files($data);

    my $stunnel_conf = restreamconf_stunnel_conf($data);
    if (defined($stunnel_conf)) {
        my ($stunnel_dir) = $stunnel_path =~ /^(.*)\/[^\/]+$/;
        make_dir($stunnel_dir, 0755, 1) if ($stunnel_dir && !-d $stunnel_dir);
        open(my $stunnel, '>', $stunnel_path) || &error("Failed to write $stunnel_path: $!");
        print $stunnel $stunnel_conf;
        close($stunnel);

        if ($stunnel_path ne $legacy_stunnel_path) {
            restreamconf_remove_generated_file($legacy_stunnel_path);
        }
    }
    else {
        restreamconf_remove_generated_file($stunnel_path);
        if ($stunnel_path ne $legacy_stunnel_path) {
            restreamconf_remove_generated_file($legacy_stunnel_path);
        }
    }
}


sub restreamconf_enabled_rtmps_local_ports {
    my ($data) = @_;
    my @ports;
    my $rtmps_index = 0;
    foreach my $entry (restreamconf_enabled_rtmps_streams($data)) {
        push(@ports, restreamconf_stream_local_port($rtmps_index++));
    }
    return @ports;
}

sub restreamconf_listening_socket_inodes_for_port {
    my ($port) = @_;
    my %inodes;
    my $hex_port = uc(sprintf('%04X', $port));

    foreach my $path ('/proc/net/tcp', '/proc/net/tcp6') {
        next if (!-r $path);
        open(my $fh, '<', $path) || next;
        while (my $line = <$fh>) {
            next if ($line !~ /^\s*\d+:/);
            my @fields = split(' ', $line);
            next if (@fields < 10);
            my $local = $fields[1];
            my $state = $fields[3];
            my $inode = $fields[9];
            next if ($state ne '0A' || $local !~ /:$hex_port$/ || $inode !~ /^\d+$/ || $inode == 0);
            $inodes{$inode} = 1;
        }
        close($fh);
    }

    return keys(%inodes);
}

sub restreamconf_pids_for_socket_inodes {
    my (@inodes) = @_;
    my %wanted = map { $_ => 1 } @inodes;
    my %pids;
    return () if (!%wanted);

    opendir(my $proc, '/proc') || return ();
    while (my $pid = readdir($proc)) {
        next if ($pid !~ /^\d+$/);
        my $fd_dir = "/proc/$pid/fd";
        opendir(my $fds, $fd_dir) || next;
        while (my $fd = readdir($fds)) {
            next if ($fd =~ /^\.\.?$/);
            my $target = readlink("$fd_dir/$fd");
            if (defined($target) && $target =~ /^socket:\[(\d+)\]$/ && $wanted{$1}) {
                $pids{$pid} = 1;
                last;
            }
        }
        closedir($fds);
    }
    closedir($proc);
    return keys(%pids);
}

sub restreamconf_listening_pids_for_port {
    my ($port) = @_;
    return () if (!restreamconf_valid_port($port));

    my %pids;
    my $ss = `ss -H -ltnp 'sport = :$port' 2>/dev/null`;
    while ($ss =~ /pid=(\d+)/g) {
        $pids{$1} = 1;
    }

    if (!%pids) {
        my $lsof = `lsof -nP -iTCP:$port -sTCP:LISTEN -t 2>/dev/null`;
        foreach my $line (split(/\n/, $lsof)) {
            $pids{$line} = 1 if ($line =~ /^\d+$/);
        }
    }

    if (!%pids) {
        foreach my $pid (restreamconf_pids_for_socket_inodes(restreamconf_listening_socket_inodes_for_port($port))) {
            $pids{$pid} = 1;
        }
    }

    return keys(%pids);
}

sub restreamconf_pid_command {
    my ($pid) = @_;
    return '' if (!defined($pid) || $pid !~ /^\d+$/);
    my $comm = '';
    if (open(my $fh, '<', "/proc/$pid/comm")) {
        $comm = <$fh> || '';
        close($fh);
    }
    chomp($comm);
    return $comm;
}

sub restreamconf_pid_is_stunnel {
    my ($pid) = @_;
    return (restreamconf_pid_command($pid) =~ /^stunnel/) ? 1 : 0;
}

sub restreamconf_stunnel_pids_for_port {
    my ($port) = @_;
    return grep { restreamconf_pid_is_stunnel($_) } restreamconf_listening_pids_for_port($port);
}

sub restreamconf_release_stunnel_ports {
    my ($data) = @_;
    my %released;

    foreach my $port (restreamconf_enabled_rtmps_local_ports($data)) {
        # Never kill a process that is not stunnel, even if it happens to
        # listen on one of the module's local tunnel ports.
        my @pids = restreamconf_stunnel_pids_for_port($port);
        next if (!@pids);

        kill('TERM', @pids);
        for (my $i = 0; $i < 10 && restreamconf_stunnel_pids_for_port($port); $i++) {
            select(undef, undef, undef, 0.2);
        }

        @pids = restreamconf_stunnel_pids_for_port($port);
        kill('KILL', @pids) if (@pids);
        for (my $i = 0; $i < 10 && restreamconf_stunnel_pids_for_port($port); $i++) {
            select(undef, undef, undef, 0.2);
        }

        $released{$port} = 1 if (!restreamconf_stunnel_pids_for_port($port));
    }

    return sort { $a <=> $b } keys(%released);
}

sub restreamconf_has_systemd {
    return (-d '/run/systemd/system' && restreamconf_find_command('systemctl')) ? 1 : 0;
}

sub restreamconf_find_command {
    my ($name) = @_;
    foreach my $dir (split(/:/, $ENV{'PATH'} || ''), '/usr/sbin', '/usr/bin', '/sbin', '/bin', '/usr/local/sbin', '/usr/local/bin') {
        return "$dir/$name" if ($dir ne '' && -x "$dir/$name" && !-d "$dir/$name");
    }
    return undef;
}

sub restreamconf_nginx_unit_name {
    my $unit = restreamconf_safe_service_name($config{'nginx_unit'} || 'restreamconf-nginx', 'restreamconf-nginx');
    $unit =~ s/\.service$//;
    return $unit;
}

sub restreamconf_nginx_unit_path {
    return '/etc/systemd/system/' . restreamconf_nginx_unit_name() . '.service';
}

sub restreamconf_nginx_unit_content {
    my ($nginx_path) = @_;
    my $nginx_bin = restreamconf_find_command('nginx') || '/usr/sbin/nginx';
    my $args = join(' ', restreamconf_nginx_command_args($nginx_path));
    my $pid_path = restreamconf_nginx_pid_path();
    return "# Managed by Webmin/Virtualmin Restream Configuration.\n" .
           "# Runs the isolated RTMP-only nginx master; it never touches the host nginx.service.\n" .
           "[Unit]\n" .
           "Description=Isolated nginx RTMP restreamer (Webmin restreamconf)\n" .
           "After=network-online.target\n" .
           "Wants=network-online.target\n\n" .
           "[Service]\n" .
           "Type=forking\n" .
           "PIDFile=$pid_path\n" .
           "ExecStartPre=$nginx_bin -t -q $args\n" .
           "ExecStart=$nginx_bin $args\n" .
           "ExecReload=$nginx_bin -s reload $args\n" .
           "ExecStop=$nginx_bin -s quit $args\n" .
           "TimeoutStopSec=10\n" .
           "Restart=on-failure\n" .
           "RestartSec=5\n\n" .
           "[Install]\n" .
           "WantedBy=multi-user.target\n";
}

sub restreamconf_read_pid {
    my ($pid_path) = @_;
    open(my $fh, '<', $pid_path) || return undef;
    my $pid = <$fh> || '';
    close($fh);
    $pid =~ s/\s+//g;
    return ($pid =~ /^\d+$/) ? $pid : undef;
}

sub restreamconf_apply_nginx_unit {
    my ($nginx_path) = @_;
    my @messages;
    my $unit = restreamconf_nginx_unit_name();
    my $unit_path = restreamconf_nginx_unit_path();
    my $content = restreamconf_nginx_unit_content($nginx_path);

    my $current = '';
    if (open(my $fh, '<', $unit_path)) {
        $current = do { local $/; <$fh> };
        close($fh);
    }
    if ($current ne $content) {
        open(my $fh, '>', $unit_path) || return ("!" . &restreamconf_text('msg_unit_write_failed', $unit_path, $!));
        print $fh $content;
        close($fh);
        restreamconf_command_output('systemctl', 'daemon-reload');
        push(@messages, &restreamconf_text('msg_unit_written', $unit_path));
    }

    my ($code, $out) = restreamconf_command_output('systemctl', 'enable', "$unit.service");
    push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_enable_failed', $out) : $text{'msg_nginx_enabled'});

    my (undef, $state) = restreamconf_command_output('systemctl', 'is-active', "$unit.service");
    if ($state eq 'active') {
        ($code, $out) = restreamconf_command_output('systemctl', 'reload', "$unit.service");
        push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_reload_failed', $out) : $text{'msg_nginx_reloaded'});
        return @messages;
    }

    # A master started by an older module version runs outside systemd; stop it
    # so the service can take over the same ports and PID file.
    my $pid_path = restreamconf_nginx_pid_path();
    my $old_pid = restreamconf_read_pid($pid_path);
    if ($old_pid && kill(0, $old_pid) && restreamconf_pid_command($old_pid) =~ /^nginx/) {
        restreamconf_command_output('nginx', '-s', 'quit', restreamconf_nginx_command_args($nginx_path));
        for (my $i = 0; $i < 25 && kill(0, $old_pid); $i++) {
            select(undef, undef, undef, 0.2);
        }
        push(@messages, &restreamconf_text('msg_nginx_took_over', $old_pid));
    }

    ($code, $out) = restreamconf_command_output('systemctl', 'start', "$unit.service");
    push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_start_failed', $out) : $text{'msg_nginx_started'});
    return @messages;
}

sub restreamconf_nginx_running_pid {
    # PID of the isolated master if it is running, otherwise 0.
    my $pid = restreamconf_read_pid(restreamconf_nginx_pid_path());
    return 0 if (!$pid || !kill(0, $pid));
    my $command = restreamconf_pid_command($pid);
    return ($command eq '' || $command =~ /^nginx/) ? $pid : 0;
}

sub restreamconf_stop_services {
    # Stop the isolated RTMP nginx master. With systemd the unit is also
    # disabled, so a stopped restreamer stays stopped after a reboot.
    my $nginx_path = $config{'nginx_conf'} || '/etc/nginx/restreamconf/nginx.conf';
    my @messages;
    my $pid = restreamconf_nginx_running_pid();
    if (restreamconf_has_systemd()) {
        my $unit = restreamconf_nginx_unit_name() . '.service';
        my ($code, $out) = restreamconf_command_output('systemctl', 'disable', '--now', $unit);
        push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_stop_failed', $out) : $text{'msg_nginx_stopped_disabled'});
    }
    elsif ($pid) {
        my ($code, $out) = restreamconf_command_output('nginx', '-s', 'quit', restreamconf_nginx_command_args($nginx_path));
        push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_stop_failed', $out) : $text{'msg_nginx_stopped'});
    }
    else {
        push(@messages, $text{'msg_nginx_already_stopped'});
    }
    # A master started outside systemd, or one that ignored the quit signal.
    $pid = restreamconf_nginx_running_pid();
    if ($pid) {
        restreamconf_command_output('nginx', '-s', 'quit', restreamconf_nginx_command_args($nginx_path));
        for (my $i = 0; $i < 25 && restreamconf_nginx_running_pid(); $i++) {
            select(undef, undef, undef, 0.2);
        }
        push(@messages, '!' . &restreamconf_text('msg_nginx_not_stopped', $pid)) if (restreamconf_nginx_running_pid());
    }
    return @messages;
}

sub restreamconf_stunnel_has_other_config {
    my $own = restreamconf_stunnel_config_path();
    foreach my $file (glob('/etc/stunnel/*.conf'), glob('/etc/stunnel/conf.d/*.conf')) {
        next if ($file eq $own || $file eq '/etc/stunnel/restreamconf.conf');
        return 1 if (-s $file);
    }
    return 0;
}

sub restreamconf_apply_services {
    my ($data) = @_;
    restreamconf_write_service_files($data);
    my @messages;
    my $stunnel_service = restreamconf_safe_service_name($config{'stunnel_service'} || 'stunnel4', 'stunnel4');

    my ($code, $out);
    # Warn early when another program already uses a port the restreamer needs.
    push(@messages, restreamconf_port_conflict_messages($data));
    my $nginx_path = $config{'nginx_conf'} || '/etc/nginx/restreamconf/nginx.conf';
    my $pid_path = restreamconf_nginx_pid_path();
    my @nginx_args = restreamconf_nginx_command_args($nginx_path);
    ($code, $out) = restreamconf_command_output('nginx', '-t', @nginx_args);
    if ($code) {
        push(@messages, "!" . &restreamconf_text('msg_nginx_test_failed', $out));
    }
    elsif (restreamconf_has_systemd()) {
        push(@messages, restreamconf_apply_nginx_unit($nginx_path));
    }
    elsif (-s $pid_path) {
        ($code, $out) = restreamconf_command_output('nginx', '-s', 'reload', @nginx_args);
        if ($code) {
            ($code, $out) = restreamconf_command_output('nginx', @nginx_args);
            push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_start_failed', $out) : $text{'msg_nginx_started'});
        }
        else {
            push(@messages, $text{'msg_nginx_reloaded'});
        }
    }
    else {
        ($code, $out) = restreamconf_command_output('nginx', @nginx_args);
        push(@messages, $code ? "!" . &restreamconf_text('msg_nginx_start_failed', $out) : $text{'msg_nginx_started'});
    }
    push(@messages, $text{'msg_no_systemd'}) if (!restreamconf_has_systemd());
    if (my @icecast = restreamconf_icecast_streams($data)) {
        push(@messages, restreamconf_ffmpeg_path() ? &restreamconf_text('msg_icecast_ready', scalar(@icecast))
                                                   : '!' . $text{'msg_ffmpeg_missing'});
    }

    if (restreamconf_enabled_rtmps_streams($data)) {
        restreamconf_command_output('systemctl', 'stop', $stunnel_service);
        restreamconf_command_output('systemctl', 'kill', '-s', 'KILL', $stunnel_service);
        my @released_ports = restreamconf_release_stunnel_ports($data);
        ($code, $out) = restreamconf_command_output('systemctl', 'start', $stunnel_service);
        push(@messages, $code ? "!" . &restreamconf_text('msg_stunnel_start_failed', $stunnel_service, $out) : &restreamconf_text('msg_stunnel_started', $stunnel_service));
        # RTMPS destinations need the tunnels after a reboot as well.
        if (!$code && restreamconf_has_systemd()) {
            my ($enable_code, $enable_out) = restreamconf_command_output('systemctl', 'enable', $stunnel_service);
            push(@messages, $enable_code ? "!" . &restreamconf_text('msg_stunnel_enable_failed', $stunnel_service, $enable_out) : &restreamconf_text('msg_stunnel_enabled', $stunnel_service));
        }
        push(@messages, &restreamconf_text('msg_stunnel_released', join(', ', @released_ports))) if (@released_ports);
    }
    else {
        push(@messages, &restreamconf_text('msg_stunnel_skipped', $stunnel_service));
        # Our tunnel config was just removed. Keep the service stopped (and
        # clear a stale failed state) instead of letting it fail without a
        # config, unless stunnel still has other configuration to serve.
        if (restreamconf_has_systemd() && !restreamconf_stunnel_has_other_config()) {
            restreamconf_command_output('systemctl', 'stop', $stunnel_service);
            restreamconf_command_output('systemctl', 'reset-failed', $stunnel_service);
        }
    }
    # nginx error output can quote push URLs; never show the stream keys.
    return map { restreamconf_mask_keys_in_text($data, $_) } @messages;
}

sub restreamconf_mask_keys_in_text {
    my ($data, $value) = @_;
    foreach my $stream (sort { length($b->{'key'} || '') <=> length($a->{'key'} || '') } @{$data->{'streams'} || []}) {
        my $key = $stream->{'key'};
        next if (!defined($key) || length($key) < 3);
        my $masked = restreamconf_mask_key($key);
        $value =~ s/\Q$key\E/$masked/g;
    }
    return $value;
}



sub restreamconf_command_output {
    my (@cmd) = @_;
    return (127, 'no command specified') if (!@cmd);

    my $pid = open(my $fh, '-|');
    return (127, "failed to fork for $cmd[0]: $!") if (!defined($pid));
    if ($pid == 0) {
        open(STDERR, '>&', STDOUT);
        exec @cmd;
        print "exec failed for $cmd[0]: $!\n";
        exit 127;
    }

    my $out = do { local $/; <$fh> };
    close($fh);
    my $status = $?;
    my $code = $status == -1 ? 127 : (($status & 127) ? 128 + ($status & 127) : ($status >> 8));
    $out = '' if (!defined($out));
    chomp($out);
    return ($code, $out);
}

sub restreamconf_nginx_include_status {
    my $nginx_path = $config{'nginx_conf'} || '/etc/nginx/restreamconf/nginx.conf';
    return $text{'diag_host_not_managed'} if (restreamconf_isolated_nginx());
    my $main_conf = restreamconf_nginx_main_conf_path();
    return 'main nginx config is not readable' if (!$main_conf || !-r $main_conf);
    open(my $fh, '<', $main_conf) || return "failed to read $main_conf: $!";
    my $content = do { local $/; <$fh> };
    close($fh);
    return ($content =~ /^\s*include\s+\Q$nginx_path\E\s*;\s*$/m) ? 'included' : 'missing include';
}

sub restreamconf_render_diagnostics {
    my ($data) = @_;
    my $nginx_path = $config{'nginx_conf'} || '/etc/nginx/restreamconf/nginx.conf';
    $data = restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
    my @rtmps = restreamconf_enabled_rtmps_streams($data);
    my @ports = restreamconf_enabled_rtmps_local_ports($data);
    my $local_host = restreamconf_safe_local_host();
    my $stunnel_path = restreamconf_stunnel_config_path();
    my @nginx_args = restreamconf_nginx_command_args($nginx_path);
    my ($nginx_test_code, $nginx_test_out) = restreamconf_command_output('nginx', '-t', @nginx_args);

    my $html = '<h3>' . $text{'diag_title'} . '</h3>';
    $html .= '<p>' . $text{'diag_intro'} . '</p>';
    $html .= &ui_columns_start([ $text{'diag_check'}, $text{'diag_result'} ], 100);
    $html .= &ui_columns_row([ $text{'diag_rtmps_method'}, $text{'diag_rtmps_method_value'} ]);
    $html .= &ui_columns_row([ $text{'diag_nginx_mode'}, $text{'diag_nginx_mode_value'} ]);
    $html .= &ui_columns_row([ $text{'diag_nginx_prefix'}, &html_escape(restreamconf_nginx_prefix()) ]);
    $html .= &ui_columns_row([ $text{'diag_nginx_conf'}, &html_escape(&restreamconf_text(-r $nginx_path ? 'diag_readable' : 'diag_missing', $nginx_path)) ]);
    $html .= &ui_columns_row([ $text{'diag_host_nginx'}, &html_escape(restreamconf_nginx_include_status()) ]);
    $html .= &ui_columns_row([ 'nginx -t', &html_escape(($nginx_test_code == 0 ? 'OK' : &restreamconf_text('diag_failed_code', $nginx_test_code)) . ($nginx_test_out ? ": $nginx_test_out" : '')) ]);
    foreach my $input (@{$data->{'inputs'} || []}) {
        my $incoming_port = int($input->{'incoming_port'} || $DEFAULT_INCOMING_PORT);
        my @incoming_pids = restreamconf_listening_pids_for_port($incoming_port);
        my $input_name = $input->{'name'} || $input->{'id'} || 'input';
        $html .= &ui_columns_row([ &html_escape(&restreamconf_text('diag_listener', $input_name)), &html_escape(@incoming_pids ? join(', ', sort { $a <=> $b } @incoming_pids) : &restreamconf_text('diag_no_listener', $incoming_port)) ]);
    }
    $html .= &ui_columns_row([ $text{'diag_rtmps_count'}, &html_escape(scalar(@rtmps)) ]);
    $html .= &ui_columns_row([ $text{'diag_stunnel_conf'}, &html_escape(&restreamconf_text(-r $stunnel_path ? 'diag_readable' : 'diag_missing', $stunnel_path)) ]);
    $html .= &ui_columns_row([ $text{'diag_stunnel_ports'}, &html_escape(@ports ? join(', ', @ports) : '-') ]);
    my @icecast = restreamconf_icecast_streams($data);
    my $ffmpeg = restreamconf_ffmpeg_path();
    $html .= &ui_columns_row([ $text{'diag_icecast_count'}, &html_escape(scalar(@icecast)) ]);
    $html .= &ui_columns_row([ 'ffmpeg', &html_escape($ffmpeg || $text{'diag_ffmpeg_missing'}) ]);
    $html .= &ui_columns_end();

    if (@icecast) {
        $html .= '<h4>' . $text{'diag_icecast_title'} . '</h4>';
        $html .= &ui_columns_start([ $text{'st_name'}, $text{'diag_icecast_target'}, $text{'diag_icecast_state'} ], 100);
        my %labels = map { $_->[0] => $_->[1] } restreamconf_audio_formats();
        foreach my $entry (@icecast) {
            my ($stream, $parsed) = @{$entry};
            my $state = restreamconf_icecast_state($stream);
            my $target = ($parsed->{'tls'} ? 'https' : 'http') . "://$parsed->{user}\@$parsed->{host}:$parsed->{port}$parsed->{mount} (" .
                         ($labels{$stream->{'audio'} || ''} || $labels{'mp3_128'}) . ')';
            my $state_text = &restreamconf_text('icecast_state_' . $state->{'state'}, restreamconf_mask_keys_in_text($data, $state->{'message'}));
            $html .= &ui_columns_row([ &html_escape($stream->{'name'} || $stream->{'id'}), &html_escape($target), &html_escape($state_text) ]);
        }
        $html .= &ui_columns_end();
        $html .= '<p class="rc-hint">' . &html_escape(&restreamconf_text('diag_icecast_logs', restreamconf_icecast_dir())) . '</p>';
    }

    if (@rtmps) {
        $html .= '<h4>' . $text{'diag_targets'} . '</h4>';
        $html .= &ui_columns_start([ $text{'st_name'}, $text{'diag_action'} ], 100);
        my $rtmps_index = 0;
        foreach my $entry (@rtmps) {
            my ($stream, $parsed) = @{$entry};
            my $local_port = restreamconf_stream_local_port($rtmps_index++);
            my $path = $parsed->{'path'};
            my $key = $stream->{'key'} || '';
            $path =~ s/\/\Q$key\E$/'\/' . restreamconf_mask_key($key)/e if ($key ne '');
            my $action = &restreamconf_text('diag_action_value', "rtmp://$local_host:$local_port$path", "$parsed->{'host'}:$parsed->{'port'}");
            $html .= &ui_columns_row([ &html_escape($stream->{'name'} || $stream->{'id'} || 'stream'), &html_escape($action) ]);
        }
        $html .= &ui_columns_end();
    }

    return $html;
}

sub restreamconf_isolated_nginx_status {
    my $pid_path = restreamconf_nginx_pid_path();
    return $text{'nginx_state_not_started'} . restreamconf_nginx_boot_state() if (!-s $pid_path);
    open(my $fh, '<', $pid_path) || return $text{'nginx_state_unreadable'};
    my $pid = <$fh> || '';
    close($fh);
    $pid =~ s/\s+//g;
    return $text{'nginx_state_invalid'} if ($pid !~ /^\d+$/);
    my $state = (kill(0, $pid) || -d "/proc/$pid") ? &restreamconf_text('nginx_state_active', $pid) : $text{'nginx_state_stale'};
    return $state . restreamconf_nginx_boot_state();
}

sub restreamconf_nginx_boot_state {
    return '' if (!restreamconf_has_systemd());
    my (undef, $enabled) = restreamconf_command_output('systemctl', 'is-enabled', restreamconf_nginx_unit_name() . '.service');
    return ($enabled eq 'enabled') ? ', ' . $text{'boot_enabled'} : ', ' . $text{'boot_disabled'};
}

sub restreamconf_mask_key {
    my ($key) = @_;
    return '' if (!defined($key) || $key eq '');
    return '****' if (length($key) <= 8);
    return substr($key, 0, 4) . '****';
}

sub restreamconf_display_stream_url {
    my ($stream) = @_;
    my $url = $stream->{'url'} || '';
    my $key = $stream->{'key'} || '';
    $url =~ s/^\s+|\s+$//g;
    $key =~ s/^\s+|\s+$//g;
    # The Icecast password is never part of the URL.
    return $url if ($key eq '' || restreamconf_is_icecast_url($url));
    my $masked = restreamconf_mask_key($key);
    # Hide the key whether it is stored separately or already in the URL.
    return $url =~ /\/\Q$key\E$/ ? substr($url, 0, length($url) - length($key)) . $masked
                                  : restreamconf_normalize_stream_url($url, $masked);
}

sub restreamconf_service_active {
    my ($service) = @_;
    $service = restreamconf_safe_service_name($service, '');
    return 'unknown' if ($service eq '');
    my (undef, $status) = restreamconf_command_output('systemctl', 'is-active', $service);
    return $status || 'unknown';
}

sub restreamconf_status_html {
    # Coloured status pill with inline styles, so it also renders on the
    # Virtualmin dashboard where the module stylesheet is not loaded.
    my ($kind, $label) = @_;
    my %styles = (
        live => 'background:rgba(40,167,69,.15);border:1px solid rgba(40,167,69,.6);color:#1e7e34',
        warn => 'background:rgba(255,152,0,.15);border:1px solid rgba(255,152,0,.7);color:#a15c00',
        off  => 'background:rgba(128,128,128,.12);border:1px solid rgba(128,128,128,.5);color:#6c757d',
        info => 'background:rgba(0,123,255,.12);border:1px solid rgba(0,123,255,.5);color:#0056b3',
    );
    return '<span class="rc-status rc-st-' . $kind . '" style="' . ($styles{$kind} || $styles{'off'}) .
           ';border-radius:1em;font-size:.85em;font-weight:bold;padding:.1em .65em;white-space:nowrap">' . &html_escape($label) . '</span>';
}

sub restreamconf_stream_status {
    my ($data, $stream) = @_;
    my $group = restreamconf_stream_group($data, $stream);
    return ('live', $text{'status_active'}) if (restreamconf_stream_active($data, $stream));
    return ('off', $text{'status_disabled'}) if (!$stream->{'enabled'});
    return ('warn', $text{'status_group_off'}) if (!$group->{'enabled'});
    return ('warn', $text{'status_no_url'});
}

sub restreamconf_render_status_table {
    my ($data) = @_;
    $data = restreamconf_normalize_groups(restreamconf_normalize_inputs($data));
    my $html = &ui_columns_start([ $text{'st_type'}, $text{'st_name'}, $text{'st_status'}, $text{'st_endpoint'} ], 100);
    foreach my $input (@{$data->{'inputs'} || []}) {
        $html .= &ui_columns_row([ $text{'st_incoming'}, &html_escape($input->{'name'} || $input->{'id'}),
                                   restreamconf_status_html('info', $text{'st_ingest'}), '<code>' . &html_escape(restreamconf_incoming_endpoint($data, $input)) . '</code>' ]);
    }
    foreach my $group (@{$data->{'groups'} || []}) {
        my $group_state = $group->{'enabled'} ? restreamconf_status_html('live', $text{'status_enabled'}) : restreamconf_status_html('off', $text{'status_disabled'});
        $html .= &ui_columns_row([ $text{'st_group'}, '<b>' . &html_escape($group->{'name'} || $group->{'id'}) . '</b>', $group_state, '' ]);
        foreach my $stream (@{$data->{'streams'} || []}) {
            next if (($stream->{'group_id'} || restreamconf_default_group_id()) ne $group->{'id'});
            my ($kind, $label) = restreamconf_stream_status($data, $stream);
            my $input = restreamconf_stream_input($data, $stream);
            my $endpoint = restreamconf_display_stream_url($stream);
            my $input_name = $input->{'name'} || $input->{'id'};
            $html .= &ui_columns_row([ $text{'st_outgoing'}, '&nbsp;&nbsp;' . &html_escape($stream->{'name'} || $stream->{'id'}),
                                       restreamconf_status_html($kind, $label) . ' ' . &html_escape(&restreamconf_text('st_from', $input_name)),
                                       '<code>' . &html_escape($endpoint || '-') . '</code>' ]);
        }
    }
    $html .= &ui_columns_end();
    return $html;
}

sub restreamconf_text {
    # Like Webmin's &text(): replace $1, $2, ... in a language string.
    my ($key, @args) = @_;
    my $value = defined($text{$key}) ? $text{$key} : $key;
    $value =~ s/\$(\d+)/defined($args[$1 - 1]) ? $args[$1 - 1] : "\$$1"/ge;
    return $value;
}

# Found next to this file, whatever the working directory is.
my $deps_file = File::Basename::dirname(__FILE__) . '/restreamconf-deps.pl';
require $deps_file;

1;
