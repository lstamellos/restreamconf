#!/usr/bin/perl

require './restreamconf-lib.pl';

&ui_print_header(undef, $text{'dashboard_title'}, '', undef, 1, 1);

my $data = restreamconf_read_config();
print '<h3>' . $text{'dash_services'} . '</h3>';
print &ui_columns_start([ $text{'dash_service'}, $text{'st_status'} ], 100);
my $stunnel_service = restreamconf_safe_service_name($config{'stunnel_service'} || 'stunnel4', 'stunnel4');
print &ui_columns_row([ $text{'dash_nginx'}, &html_escape(restreamconf_isolated_nginx_status()) ]);
print &ui_columns_row([ &html_escape($stunnel_service), &html_escape(restreamconf_service_active($stunnel_service)) ]);
print &ui_columns_end();

print restreamconf_deps_html();
if (my @conflicts = restreamconf_port_conflicts($data)) {
    print '<h3>' . $text{'conflict_title'} . '</h3>' . &ui_alert_box(join('<br>', map {
        &html_escape(&restreamconf_text('conflict_' . $_->{'kind'}, $_->{'port'}, $_->{'command'} || '?', $_->{'pid'}, $_->{'label'}))
    } @conflicts), 'warn');
}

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
print '<p>' . $text{'dash_inactive_note'} . '</p>';
print restreamconf_render_diagnostics($data);

&ui_print_footer('index.cgi', $text{'index_title'});
