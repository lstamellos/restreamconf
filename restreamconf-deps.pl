# restreamconf-deps.pl - dependency checks, installation and port-conflict
# checks for the restream module. Loaded by restreamconf-lib.pl.
#
# Rules this file follows:
#  - It never restarts, reloads or stops a service that already exists. A
#    web server (Apache, an existing nginx for Discourse/PeerTube, ...) keeps
#    running exactly as it is.
#  - Packages are installed with --no-upgrade, so nothing already installed is
#    upgraded (and so nothing needs a restart).
#  - While apt runs, a temporary policy-rc.d keeps nginx and stunnel4 from
#    being started or restarted by their package scripts, and needrestart is
#    told not to restart anything.
#  - Everything is idempotent: when all dependencies are present nothing runs.

our $POLICY_RC_D = '/usr/sbin/policy-rc.d';
our $POLICY_MARKER = '# restreamconf-temporary-policy';

sub restreamconf_nginx_has_rtmp {
    my $nginx = restreamconf_find_command('nginx') || return 0;
    my ($code, $out) = restreamconf_command_output($nginx, '-V');
    return 1 if ($out =~ /rtmp/i);
    foreach my $dir ('/usr/lib/nginx/modules', '/usr/lib64/nginx/modules', '/usr/share/nginx/modules', '/etc/nginx/modules') {
        return 1 if (glob("$dir/*rtmp*.so"));
    }
    return 0;
}

sub restreamconf_deps_list {
    # One entry per dependency: id, ok flag and the apt package that provides it.
    my $nginx = restreamconf_find_command('nginx') ? 1 : 0;
    return (
        { id => 'nginx', ok => $nginx, required => 1, package => 'nginx' },
        { id => 'rtmp', ok => ($nginx && restreamconf_nginx_has_rtmp()) ? 1 : 0, required => 1, package => 'libnginx-mod-rtmp' },
        { id => 'ffmpeg', ok => restreamconf_ffmpeg_path() ? 1 : 0, required => 0, package => 'ffmpeg' },
        { id => 'stunnel', ok => (restreamconf_find_command('stunnel4') || restreamconf_find_command('stunnel')) ? 1 : 0,
          required => 0, package => 'stunnel4' },
        { id => 'ssl', ok => (eval { require IO::Socket::SSL; 1 } ? 1 : 0), required => 0, package => 'libio-socket-ssl-perl' },
    );
}

sub restreamconf_deps_missing_packages {
    my %seen;
    return grep { !$seen{$_}++ } map { $_->{'package'} } grep { !$_->{'ok'} } restreamconf_deps_list();
}

sub restreamconf_apt_package_installed {
    my ($package) = @_;
    my ($code, $out) = restreamconf_command_output('dpkg-query', '-W', '-f=${Status}', $package);
    return ($code == 0 && $out =~ /install ok installed/) ? 1 : 0;
}

sub restreamconf_web_listeners {
    # Commands listening on the web ports, as { port => [ command, ... ] }.
    my %found;
    foreach my $port (80, 443) {
        my %commands = map { restreamconf_pid_command($_) => 1 } restreamconf_listening_pids_for_port($port);
        delete $commands{''};
        $found{$port} = [ sort keys(%commands) ] if (%commands);
    }
    return \%found;
}

sub restreamconf_web_listeners_text {
    my ($listeners) = @_;
    return join('; ', map { "$_: " . join(', ', @{$listeners->{$_}}) } sort { $a <=> $b } keys(%{$listeners}));
}

sub restreamconf_install_policy_guard {
    # Keep package scripts from starting or restarting nginx and stunnel4.
    # An existing policy-rc.d belongs to the administrator and is left alone.
    if (-e $POLICY_RC_D) {
        open(my $fh, '<', $POLICY_RC_D) || return 0;
        my $first = do { local $/; <$fh> };
        close($fh);
        return 0 if (!defined($first) || index($first, $POLICY_MARKER) < 0);
    }
    open(my $fh, '>', $POLICY_RC_D) || return 0;
    print $fh "#!/bin/sh\n$POLICY_MARKER (removed when the package installation ends)\n" .
              "case \"\$1\" in nginx|stunnel4|stunnel) exit 101 ;; esac\nexit 0\n";
    close($fh);
    chmod(0755, $POLICY_RC_D);
    return 1;
}

sub restreamconf_remove_policy_guard {
    return if (!-e $POLICY_RC_D);
    open(my $fh, '<', $POLICY_RC_D) || return;
    my $content = do { local $/; <$fh> };
    close($fh);
    unlink($POLICY_RC_D) if (defined($content) && index($content, $POLICY_MARKER) >= 0);
}

sub restreamconf_apt_install {
    my (@packages) = @_;
    my @cmd = ('env', 'DEBIAN_FRONTEND=noninteractive', 'NEEDRESTART_MODE=l', 'NEEDRESTART_SUSPEND=1', 'APT_LISTCHANGES_FRONTEND=none');
    my $timeout = restreamconf_find_command('timeout');
    push(@cmd, $timeout, '1500') if ($timeout);
    push(@cmd, restreamconf_find_command('apt-get'), '-y', '--no-upgrade', '-o', 'DPkg::Lock::Timeout=180',
         '-o', 'Dpkg::Options::=--force-confold', '-o', 'Dpkg::Options::=--force-confdef', 'install', @packages);
    return restreamconf_command_output(@cmd);
}

sub restreamconf_tail_lines {
    my ($text, $count) = @_;
    my @lines = split(/\n/, $text || '');
    @lines = @lines[-$count .. -1] if (@lines > $count);
    return join(' | ', grep { /\S/ } @lines);
}

sub restreamconf_secure_fresh_system_nginx {
    # Called only when this run installed the system nginx package. The module
    # needs the nginx binary only (it runs its own isolated master), so the
    # package's own nginx.service must not grab ports 80/443 at the next boot.
    my ($listeners) = @_;
    my @messages;
    return @messages if (!restreamconf_has_systemd());
    return @messages if (defined($config{'deps_disable_system_nginx'}) && $config{'deps_disable_system_nginx'} =~ /^(0|no|false)$/i);
    my $service = restreamconf_safe_service_name($config{'nginx_service'} || 'nginx', 'nginx') . '.service';
    my ($code, $out) = restreamconf_command_output('systemctl', 'disable', '--now', $service);
    push(@messages, $code ? '!' . &restreamconf_text('deps_nginx_disable_failed', $service, $out)
                          : &restreamconf_text('deps_nginx_disabled', $service));
    restreamconf_command_output('systemctl', 'reset-failed', $service);
    # The package enables a "default" site on port 80. Remove only that link,
    # and only while another server holds the web ports.
    my $default = '/etc/nginx/sites-enabled/default';
    if (%{$listeners} && -l $default && (readlink($default) || '') =~ m{sites-available/default$}) {
        push(@messages, &restreamconf_text('deps_nginx_default_removed', $default)) if (unlink($default));
    }
    return @messages;
}

sub restreamconf_deps_install {
    # Installs the missing dependencies. $manual is true when the administrator
    # pressed the button (then the auto-install setting is not consulted).
    my ($manual) = @_;
    my @messages;
    my @missing = restreamconf_deps_missing_packages();
    return ($text{'deps_all_present'}) if (!@missing);

    if (!$manual && defined($config{'deps_auto_install'}) && $config{'deps_auto_install'} =~ /^(0|no|false)$/i) {
        return (&restreamconf_text('deps_auto_off', join(' ', @missing)));
    }
    if (!restreamconf_find_command('apt-get') || !restreamconf_find_command('dpkg-query')) {
        return ('!' . &restreamconf_text('deps_no_apt', join(' ', @missing)));
    }

    my $nginx_before = (restreamconf_find_command('nginx') || restreamconf_apt_package_installed('nginx')) ? 1 : 0;
    my $listeners = restreamconf_web_listeners();
    push(@messages, &restreamconf_text('deps_web_in_use', restreamconf_web_listeners_text($listeners))) if (%{$listeners});
    push(@messages, &restreamconf_text('deps_installing', join(' ', @missing)));

    my $guard = restreamconf_install_policy_guard();
    push(@messages, $text{'deps_policy_existing'}) if (!$guard);
    my ($code, $out) = eval { restreamconf_apt_install(@missing) };
    if (!$@ && $code && $out =~ /Unable to locate package|has no installation candidate/) {
        restreamconf_command_output('env', 'DEBIAN_FRONTEND=noninteractive', restreamconf_find_command('apt-get'), '-qq', 'update');
        ($code, $out) = eval { restreamconf_apt_install(@missing) };
    }
    my $error = $@;
    restreamconf_remove_policy_guard() if ($guard);
    if ($error || $code) {
        push(@messages, '!' . &restreamconf_text('deps_install_failed', restreamconf_tail_lines($error || $out, 8)));
        push(@messages, $text{'deps_nothing_changed'});
        return @messages;
    }

    foreach my $dep (restreamconf_deps_list()) {
        push(@messages, $dep->{'ok'} ? &restreamconf_text('deps_ok_' . $dep->{'id'})
                                     : ($dep->{'required'} ? '!' : '') . &restreamconf_text('deps_still_missing', $text{'deps_name_' . $dep->{'id'}}));
    }
    if (!$nginx_before && restreamconf_find_command('nginx')) {
        push(@messages, restreamconf_secure_fresh_system_nginx($listeners));
    }
    elsif ($nginx_before) {
        push(@messages, $text{'deps_nginx_untouched'});
    }
    return @messages;
}

sub restreamconf_pid_ppid {
    my ($pid) = @_;
    open(my $fh, '<', "/proc/$pid/stat") || return 0;
    my $line = <$fh>;
    close($fh);
    return (defined($line) && $line =~ /^\d+ \(.*\) \S (\d+)/s) ? $1 : 0;
}

sub restreamconf_pid_is_restreamer {
    # The isolated master and its workers.
    my ($pid) = @_;
    my $master = restreamconf_nginx_running_pid();
    return 0 if (!$master);
    return ($pid == $master || restreamconf_pid_ppid($pid) == $master) ? 1 : 0;
}

sub restreamconf_port_conflicts {
    # Ports the restreamer needs that another program already listens on.
    my ($data) = @_;
    my %wanted;
    foreach my $input (@{$data->{'inputs'} || []}) {
        $wanted{int($input->{'incoming_port'})} = [ 'input', $input->{'name'} || $input->{'id'} ];
    }
    my $stat_port = restreamconf_stat_port();
    $wanted{$stat_port} = [ 'stat', '' ] if ($stat_port);
    my %tunnel = map { $_ => 1 } restreamconf_enabled_rtmps_local_ports($data);
    $wanted{$_} = [ 'tunnel', '' ] foreach (keys(%tunnel));

    my @conflicts;
    foreach my $port (sort { $a <=> $b } keys(%wanted)) {
        foreach my $pid (sort { $a <=> $b } restreamconf_listening_pids_for_port($port)) {
            next if (restreamconf_pid_is_restreamer($pid));
            # Leftover stunnel on a tunnel port is released by Save and apply.
            next if ($tunnel{$port} && restreamconf_pid_is_stunnel($pid));
            push(@conflicts, { port => $port, kind => $wanted{$port}->[0], label => $wanted{$port}->[1],
                               pid => $pid, command => restreamconf_pid_command($pid) });
        }
    }
    return @conflicts;
}

sub restreamconf_port_conflict_messages {
    my ($data) = @_;
    return map { '!' . &restreamconf_text('conflict_' . $_->{'kind'}, $_->{'port'}, $_->{'command'} || '?', $_->{'pid'}, $_->{'label'}) }
           restreamconf_port_conflicts($data);
}

sub restreamconf_deps_notice_html {
    # Shown on the configuration page when nginx or its RTMP module is missing.
    my @required_missing = grep { !$_->{'ok'} && $_->{'required'} } restreamconf_deps_list();
    return '' if (!@required_missing);
    return &ui_alert_box('<b>' . $text{'deps_notice_title'} . '</b> ' . $text{'deps_notice_body'} .
                         ' <a href="dashboard.cgi#rc-deps">' . $text{'btn_diagnostics'} . '</a>', 'warn');
}

sub restreamconf_deps_html {
    my @deps = restreamconf_deps_list();
    my $html = '<h3 id="rc-deps">' . $text{'deps_title'} . '</h3><p>' . $text{'deps_intro'} . '</p>';
    $html .= &ui_columns_start([ $text{'deps_col_name'}, $text{'deps_col_package'}, $text{'st_status'} ], 100);
    foreach my $dep (@deps) {
        $html .= &ui_columns_row([ $text{'deps_name_' . $dep->{'id'}}, '<code>' . $dep->{'package'} . '</code>',
                                   restreamconf_status_html($dep->{'ok'} ? 'live' : 'off', $dep->{'ok'} ? $text{'deps_present'} : $text{'deps_missing'}) ]);
    }
    $html .= &ui_columns_end();
    if (restreamconf_deps_missing_packages()) {
        $html .= &ui_form_start('deps.cgi', 'post') . &ui_submit($text{'deps_install_btn'}) . &ui_form_end();
        $html .= '<p>' . $text{'deps_install_note'} . '</p>';
    }
    return $html;
}

1;
