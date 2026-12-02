#!/usr/bin/perl
# icecast-push.pl - send the audio of one incoming RTMP stream to an external
# Icecast server. Started by the isolated nginx-rtmp (exec_push) for every
# publish, as the nginx worker user:
#
#   icecast-push.pl <destination settings file> <rtmp input url>
#
# The settings file is written by the Webmin module and holds the server,
# mountpoint, source password and audio format. The password is sent from
# here and never appears on a command line, so it is not visible in ps.
# ffmpeg only extracts and encodes the audio and writes it to a pipe.
use strict;
use warnings;
use IO::Socket::INET;
use MIME::Base64 qw(encode_base64);
use POSIX qw(WNOHANG);

my ($settings_file, $input_url) = @ARGV;
die "usage: $0 <settings file> <rtmp input url>\n" if (!$settings_file || !$input_url || $input_url !~ m!^rtmp://[^\s]+$!);

umask(027);
my %cfg = read_settings($settings_file);
my $status_file = $cfg{'status'} || '';
my $log_file = $cfg{'log'} || '';
open_log($log_file);

my %formats = (
    mp3_128    => [ 'audio/mpeg', [ '-c:a', 'libmp3lame', '-b:a', '128k', '-f', 'mp3' ] ],
    mp3_192    => [ 'audio/mpeg', [ '-c:a', 'libmp3lame', '-b:a', '192k', '-f', 'mp3' ] ],
    mp3_320    => [ 'audio/mpeg', [ '-c:a', 'libmp3lame', '-b:a', '320k', '-f', 'mp3' ] ],
    aac_copy   => [ 'audio/aac',  [ '-c:a', 'copy', '-f', 'adts' ] ],
    aac_128    => [ 'audio/aac',  [ '-c:a', 'aac', '-b:a', '128k', '-f', 'adts' ] ],
    opus_96    => [ 'audio/ogg',  [ '-c:a', 'libopus', '-b:a', '96k', '-f', 'ogg' ] ],
    vorbis_128 => [ 'audio/ogg',  [ '-c:a', 'libvorbis', '-b:a', '128k', '-f', 'ogg' ] ],
);
my $format = $formats{$cfg{'format'} || ''} || $formats{'mp3_128'};
my ($content_type, $codec_args) = @{$format};

my $ffmpeg_pid;
my $stopping = 0;
foreach my $signal ('TERM', 'INT', 'HUP') {
    $SIG{$signal} = sub { $stopping = 1; stop_ffmpeg(); write_status('stopped', ''); exit 0; };
}
$SIG{'PIPE'} = 'IGNORE';

my $sock = connect_icecast();
start_ffmpeg();
write_status('connected', '');
logmsg("connected to $cfg{host}:$cfg{port}$cfg{mount} ($cfg{format})");

my $buffer;
while (1) {
    my $read = sysread(FFMPEG, $buffer, 16384);
    if (!defined($read)) {
        next if ($!{EINTR});
        fail("reading from ffmpeg failed: $!", 0);
    }
    if ($read == 0) {
        # The publisher stopped or ffmpeg exited; nginx starts us again on the next publish.
        stop_ffmpeg();
        write_status('stopped', 'input ended');
        logmsg('input ended');
        exit 0;
    }
    my $offset = 0;
    while ($offset < $read) {
        my $written = syswrite($sock, $buffer, $read - $offset, $offset);
        if (!defined($written)) {
            next if ($!{EINTR});
            fail("connection to the Icecast server lost: $!", 0);
        }
        $offset += $written;
    }
}

sub read_settings {
    my ($file) = @_;
    open(my $fh, '<', $file) || die "cannot read $file: $!\n";
    my %settings;
    while (my $line = <$fh>) {
        chomp($line);
        next if ($line =~ /^\s*(#|$)/);
        my ($key, $value) = split(/=/, $line, 2);
        next if (!defined($value));
        $value =~ s/%([0-9A-Fa-f]{2})/chr(hex($1))/eg;
        $settings{$key} = $value;
    }
    close($fh);
    $settings{'user'} = 'source' if (!defined($settings{'user'}) || $settings{'user'} eq '');
    die "incomplete settings in $file\n" if (!$settings{'host'} || !$settings{'port'} || !$settings{'mount'});
    return %settings;
}

sub open_log {
    my ($file) = @_;
    return if (!$file);
    # Keep the log small: start over once it passes 256 KB.
    my $mode = (-s $file && -s $file > 262144) ? '>' : '>>';
    if (open(my $fh, $mode, $file)) {
        close($fh);
        open(STDERR, '>>', $file);
    }
}

sub logmsg {
    my ($message) = @_;
    my @t = localtime();
    printf STDERR "%04d-%02d-%02d %02d:%02d:%02d %s\n", $t[5] + 1900, $t[4] + 1, $t[3], $t[2], $t[1], $t[0], $message;
}

sub write_status {
    my ($state, $message) = @_;
    return if (!$status_file);
    # After a reload the old and new senders overlap; an old one that stops
    # must not overwrite the state of the one that took over.
    if ($state eq 'stopped' && open(my $in, '<', $status_file)) {
        my ($pid) = join('', <$in>) =~ /^pid=(\d+)$/m;
        close($in);
        return if ($pid && $pid != $$ && kill(0, $pid));
    }
    my $tmp = "$status_file.$$";
    open(my $fh, '>', $tmp) || return;
    $message = '' if (!defined($message));
    $message =~ s/[\r\n]+/ /g;
    print $fh "state=$state\npid=$$\ntime=" . time() . "\nmessage=$message\n";
    close($fh);
    rename($tmp, $status_file);
}

sub fail {
    my ($message, $delay) = @_;
    logmsg($message);
    stop_ffmpeg();
    write_status('error', $message);
    # nginx-rtmp starts us again a few seconds after we exit; wait longer for
    # errors that a retry will not fix, so the server is not hammered.
    sleep($delay) if ($delay && !$stopping);
    exit 1;
}

sub connect_icecast {
    my $socket;
    if ($cfg{'tls'}) {
        eval { require IO::Socket::SSL; 1 } || fail('TLS needs the IO::Socket::SSL Perl module (package libio-socket-ssl-perl)', 60);
        my $verify = (defined($cfg{'tls_verify'}) && $cfg{'tls_verify'} eq '0') ? 0 : 1;
        $socket = IO::Socket::SSL->new(
            PeerHost => $cfg{'host'}, PeerPort => $cfg{'port'}, Timeout => 10,
            SSL_hostname => $cfg{'host'},
            SSL_verify_mode => $verify ? IO::Socket::SSL::SSL_VERIFY_PEER() : IO::Socket::SSL::SSL_VERIFY_NONE(),
        ) || fail("cannot connect to $cfg{host}:$cfg{port} with TLS: " . (IO::Socket::SSL::errstr() || $!), 10);
    }
    else {
        $socket = IO::Socket::INET->new(PeerAddr => $cfg{'host'}, PeerPort => $cfg{'port'}, Proto => 'tcp', Timeout => 10)
            || fail("cannot connect to $cfg{host}:$cfg{port}: $!", 10);
    }
    binmode($socket);

    # Icecast 2.4 and later take HTTP PUT; older servers only know SOURCE.
    my ($code, $line) = send_request($socket, 'PUT');
    if (defined($code) && $code =~ /^(400|405|501)$/) {
        close($socket);
        logmsg("server refused PUT ($line); retrying with the older SOURCE method");
        $socket = $cfg{'tls'}
            ? IO::Socket::SSL->new(PeerHost => $cfg{'host'}, PeerPort => $cfg{'port'}, Timeout => 10, SSL_hostname => $cfg{'host'},
                                   SSL_verify_mode => (defined($cfg{'tls_verify'}) && $cfg{'tls_verify'} eq '0') ? IO::Socket::SSL::SSL_VERIFY_NONE() : IO::Socket::SSL::SSL_VERIFY_PEER())
            : IO::Socket::INET->new(PeerAddr => $cfg{'host'}, PeerPort => $cfg{'port'}, Proto => 'tcp', Timeout => 10);
        fail("cannot reconnect to $cfg{host}:$cfg{port}", 10) if (!$socket);
        binmode($socket);
        ($code, $line) = send_request($socket, 'SOURCE');
    }
    fail("no answer from $cfg{host}:$cfg{port}", 10) if (!defined($code));
    fail("the server rejected the source user or password ($line)", 60) if ($code == 401);
    fail("the mountpoint $cfg{mount} is in use or not allowed ($line)", 15) if ($code == 403 || $code == 409);
    fail("the server answered: $line", 15) if ($code != 200 && $code != 100);
    return $socket;
}

sub send_request {
    my ($socket, $method) = @_;
    my $auth = encode_base64("$cfg{user}:" . ($cfg{'password'} || ''), '');
    my $host = $cfg{'host'} . ($cfg{'port'} == ($cfg{'tls'} ? 443 : 80) ? '' : ":$cfg{port}");
    my @headers = (
        ($method eq 'PUT' ? "PUT $cfg{mount} HTTP/1.1" : "SOURCE $cfg{mount} HTTP/1.0"),
        "Host: $host",
        "Authorization: Basic $auth",
        'User-Agent: restreamconf (Webmin)',
        "Content-Type: $content_type",
        'Ice-Public: ' . ($cfg{'public'} ? 1 : 0),
    );
    foreach my $field (['name', 'Ice-Name'], ['description', 'Ice-Description'], ['genre', 'Ice-Genre'], ['url', 'Ice-Url']) {
        my $value = $cfg{$field->[0]};
        push(@headers, "$field->[1]: $value") if (defined($value) && $value ne '' && $value !~ /[\r\n]/);
    }
    push(@headers, 'Expect: 100-continue') if ($method eq 'PUT');
    print $socket join("\r\n", @headers) . "\r\n\r\n";

    # Read the status line and the rest of the response header.
    my $response = '';
    my $ok = eval {
        local $SIG{'ALRM'} = sub { die "timeout\n" };
        alarm(10);
        while ($response !~ /\r?\n\r?\n/) {
            my $chunk;
            my $read = sysread($socket, $chunk, 1);
            last if (!$read);
            $response .= $chunk;
            last if (length($response) > 8192);
        }
        alarm(0);
        1;
    };
    alarm(0);
    return (undef, 'timeout') if (!$ok || $response eq '');
    my ($status_line) = split(/\r?\n/, $response, 2);
    my ($code) = $status_line =~ /^(?:HTTP\/\d\.\d|ICE\/\d\.\d)\s+(\d{3})/;
    return ($code, $status_line);
}

sub start_ffmpeg {
    my $ffmpeg = $cfg{'ffmpeg'} || 'ffmpeg';
    my @cmd = ($ffmpeg, '-hide_banner', '-nostdin', '-loglevel', 'error',
               '-rw_timeout', '15000000', '-i', $input_url, '-vn', '-map', '0:a:0', @{$codec_args}, 'pipe:1');
    $ffmpeg_pid = open(FFMPEG, '-|');
    fail("cannot start ffmpeg: $!", 10) if (!defined($ffmpeg_pid));
    if ($ffmpeg_pid == 0) {
        { no warnings "exec"; exec { $cmd[0] } @cmd; }
        print STDERR "cannot run $cmd[0]: $!\n";
        exit 127;
    }
    binmode(FFMPEG);
}

sub stop_ffmpeg {
    return if (!$ffmpeg_pid);
    kill('TERM', $ffmpeg_pid);
    for (my $i = 0; $i < 20; $i++) {
        last if (waitpid($ffmpeg_pid, WNOHANG) != 0);
        select(undef, undef, undef, 0.1);
    }
    kill('KILL', $ffmpeg_pid) if (kill(0, $ffmpeg_pid));
    $ffmpeg_pid = undef;
}
