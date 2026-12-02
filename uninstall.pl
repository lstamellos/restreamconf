# uninstall.pl - called by Webmin when the module is removed.

require 'restreamconf-lib.pl';

sub module_uninstall
{
    return if (!restreamconf_has_systemd());
    my $unit = restreamconf_nginx_unit_name() . '.service';
    my $unit_path = restreamconf_nginx_unit_path();
    restreamconf_command_output('systemctl', 'disable', '--now', $unit);
    # Only remove the unit file if this module wrote it.
    if (restreamconf_remove_generated_file($unit_path)) {
        restreamconf_command_output('systemctl', 'daemon-reload');
    }
}

1;
