# postinstall.pl - run by Webmin after the module is installed or upgraded.
# Installs missing dependencies (nginx with the RTMP module, ffmpeg, stunnel4,
# libio-socket-ssl-perl) without touching services that already run.

require 'restreamconf-lib.pl';

sub module_install
{
    # Nothing is installed when everything is present, so upgrades are quick.
    my @messages = eval { restreamconf_deps_install(0) };
    @messages = ("!$@") if ($@);
    foreach my $message (@messages) {
        (my $line = $message) =~ s/^!/ERROR: /;
        print "restreamconf: $line\n";
    }
}

1;
