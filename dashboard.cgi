#!/usr/bin/perl

require './restreamconf-lib.pl';

&ui_print_header(undef, $text{'dashboard_title'} || 'Restream Status', '', undef, 1, 1);

my $data = restreamconf_read_config();
print '<h3>Services</h3>';
print &ui_columns_start([ 'Service', 'Status' ], 100);
my $stunnel_service = restreamconf_safe_service_name($config{'stunnel_service'} || 'stunnel4', 'stunnel4');
print &ui_columns_row([ 'isolated RTMP nginx', &html_escape(restreamconf_isolated_nginx_status()) ]);
print &ui_columns_row([ &html_escape($stunnel_service), &html_escape(restreamconf_service_active($stunnel_service)) ]);
print &ui_columns_end();

my $live = restreamconf_live_status($data);
print '<h3>' . $text{'live_title'} . '</h3>';
if (!$live->{'running'} || !$live->{'available'}) {
    print '<p>' . ($live->{'running'} ? $text{'dash_live_unavailable'} : $text{'dash_not_running'}) . '</p>';
}
else {
    print &ui_columns_start([ $text{'st_incoming'}, $text{'st_status'}, $text{'dash_details'} ], 100);
    foreach my $input (@{$live->{'inputs'}}) {
        my @publishing = grep { $_->{'publishing'} } @{$input->{'streams'}};
        my $details = join('; ', map {
            &html_escape($_->{'name'}) . ': ' . sprintf('%.0f kbps', $_->{'bw_in'} / 1000) .
            ($_->{'width'} ? ", $_->{'width'}x$_->{'height'}" : '')
        } @publishing);
        print &ui_columns_row([ &html_escape("$input->{'name'} ($input->{'port'})"),
                                @publishing ? restreamconf_status_html('live', $text{'dash_receiving'}) : restreamconf_status_html('off', $text{'dash_no_signal'}),
                                $details || '-' ]);
    }
    print &ui_columns_end();
}

print '<h3>' . $text{'config_overview_title'} . '</h3>';
print restreamconf_render_status_table($data);
print '<p>Inactive outgoing configurations, including streams in disabled groups, are retained and shown here as inactive so they can be re-enabled later.</p>';
print restreamconf_render_diagnostics($data);

&ui_print_footer('index.cgi', 'Restream Configuration');
