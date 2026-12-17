#!/usr/bin/perl
# index.cgi - main page: restreamer status, inputs with live status, destinations.

require './restreamconf-lib.pl';
&ReadParse();

&ui_print_header(undef, $text{'index_title'}, '', undef, 1, 1);

my $data = restreamconf_read_config();
my @inputs = @{$data->{'inputs'} || []};
my @groups = @{$data->{'groups'} || []};
my @streams = @{$data->{'streams'} || []};

my %streams_by_group;
foreach my $stream (@streams) {
    my $group_id = $stream->{'group_id'} || ($groups[0] ? $groups[0]->{'id'} : restreamconf_default_group_id());
    push(@{$streams_by_group{$group_id}}, $stream);
}

# Placeholders replaced by restreamconf.js when it clones a <template>.
my $TPL_ROW = '__ROW__';
my $TPL_ID = '__ID__';
my $TPL_GROUP = '__GROUP__';

sub rc_attr { return &html_escape(defined($_[0]) ? $_[0] : ''); }

sub rc_icon {
    # Font Awesome icons with Authentic (which ships them); emoji elsewhere.
    my ($fa, $emoji) = @_;
    return ($main::current_theme || '') =~ /authentic/ ? '<i class="fa fa-fw ' . $fa . '" aria-hidden="true"></i>'
                                                     : '<span aria-hidden="true">' . $emoji . '</span>';
}

sub rc_button {
    # Bootstrap/Webmin button classes, so every theme styles it like its own buttons.
    my ($class, $label, $icon, $title, $attrs, $style) = @_;
    return '<button type="button" class="btn btn-' . ($style || 'default') . ' btn-xs ui_button rc-btn ' . rc_attr($class) . '" title="' . rc_attr($title) .
           '" aria-label="' . rc_attr($title) . '" ' . ($attrs || '') . '>' . $icon . ($label ne '' ? ' <span class="rc-btn-label">' . &html_escape($label) . '</span>' : '') . '</button>';
}

sub rc_switch {
    # A switch instead of a checkbox: themes restyle checkboxes, and the value
    # (1/0) travels in a hidden field that save.cgi reads.
    my ($name, $on, $title) = @_;
    return '<button type="button" class="rc-switch" role="switch" aria-checked="' . ($on ? 'true' : 'false') . '" title="' . rc_attr($title) .
           '" aria-label="' . rc_attr($title) . '"><span class="rc-switch-track"></span></button>' .
           '<input type="hidden" class="rc-switch-value" name="' . rc_attr($name) . '" value="' . ($on ? 1 : 0) . '">';
}

sub rc_text_input {
    my ($name, $value, $size, $attrs) = @_;
    return '<input type="text" name="' . rc_attr($name) . '" value="' . rc_attr($value) . '" size="' . int($size) . '" ' . ($attrs || '') . '>';
}

sub rc_input_options {
    my @options;
    foreach my $input (@inputs) {
        push(@options, [ $input->{'id'}, ($input->{'name'} || $text{'input_default_name'}) . ' (' . $input->{'incoming_port'} . ')' ]);
    }
    return @options;
}

sub rc_select {
    my ($name, $selected, @options) = @_;
    my $html = '<select name="' . rc_attr($name) . '">';
    foreach my $option (@options) {
        $html .= '<option value="' . rc_attr($option->[0]) . '"' . (defined($selected) && $selected eq $option->[0] ? ' selected' : '') . '>' . &html_escape($option->[1]) . '</option>';
    }
    return $html . '</select>';
}

sub rc_copy_button {
    my ($target) = @_;
    return rc_button('rc-copy', '', rc_icon('fa-clipboard', '📋'), $text{'btn_copy'}, 'data-copy="' . rc_attr($target) . '"');
}

sub rc_result_banner {
    my $result = restreamconf_load_result();
    return '' if (!$result || !$result->{'time'} || time() - $result->{'time'} > 600);
    my @messages = @{$result->{'messages'}};
    my $failed = grep { restreamconf_message_failed($_) } @messages;
    my $kind = $failed ? 'error' : $result->{'applied'} ? 'ok' : 'info';
    my $title = $failed ? ($result->{'action'} ? $text{'result_action_failed'} : $text{'result_failed'})
              : $result->{'action'} ? $text{'result_' . $result->{'action'}}
              : $result->{'applied'} ? $text{'result_applied'} : $text{'result_saved'};
    my $html = '<b>' . $title . '</b>';
    if (@messages) {
        $html .= '<ul class="rc-result-list">';
        foreach my $message (@messages) {
            my $failed_message = restreamconf_message_failed($message);
            (my $shown = $message) =~ s/^!//;
            $html .= '<li' . ($failed_message ? ' class="rc-failed"' : '') . '>' . &html_escape($shown) . '</li>';
        }
        $html .= '</ul>';
    }
    return '<div class="rc-banner">' . &ui_alert_box($html, $kind eq 'error' ? 'danger' : $kind eq 'ok' ? 'success' : 'info') . '</div>';
}

sub rc_service_controls {
    my $pid = restreamconf_nginx_running_pid();
    my $state = $pid ? restreamconf_status_html('live', &restreamconf_text('svc_running', $pid))
                     : restreamconf_status_html('off', $text{'svc_stopped'});
    my $boot = restreamconf_nginx_boot_state();
    $boot =~ s/^, //;
    my $html = '<div class="rc-controls"><span class="rc-controls-label"><b>' . $text{'svc_title'} . '</b> ' . $state .
               ($boot ne '' ? ' <span class="rc-hint">(' . &html_escape($boot) . ')</span>' : '') . '</span><span class="rc-toolbar">';
    foreach my $action ([ 'start', 'fa-play', '▶', !$pid, 'success' ], [ 'restart', 'fa-refresh', '🔄', 1, 'default' ], [ 'stop', 'fa-stop', '⏹', $pid, 'default' ]) {
        my ($name, $fa, $emoji, $enabled, $style) = @{$action};
        $html .= '<button type="submit" class="btn btn-' . $style . ' btn-xs ui_button rc-btn rc-service" formaction="action.cgi" formnovalidate name="action" value="' . $name . '"' .
                 ($enabled ? '' : ' disabled') . ' title="' . rc_attr($text{'svc_' . $name . '_title'}) . '"' .
                 ($name eq 'start' ? '' : ' data-confirm="' . rc_attr($text{'svc_' . $name . '_confirm'}) . '"') .
                 '>' . rc_icon($fa, $emoji) . ' ' . $text{'svc_' . $name} . '</button>';
    }
    $html .= '<a class="btn btn-default btn-xs ui_button rc-btn" href="dashboard.cgi" title="' . rc_attr($text{'monitoring_open_dashboard'}) . '">' .
             rc_icon('fa-heartbeat', '🩺') . ' ' . $text{'btn_diagnostics'} . '</a>';
    return $html . '</span></div>';
}

sub rc_input_row_html {
    my ($row, $input) = @_;
    my $html = '<tr class="rc-input-row" data-row="' . rc_attr($row) . '">';
    $html .= '<td>' . &ui_hidden("input_id_$row", $input->{'id'}) . rc_text_input("input_name_$row", $input->{'name'}, 20) . '</td>';
    $html .= '<td>' . rc_text_input("input_host_$row", $input->{'incoming_host'}, 26) . '</td>';
    $html .= '<td>' . rc_text_input("input_port_$row", $input->{'incoming_port'}, 7) . '</td>';
    $html .= '<td class="rc-endpoint"><div class="rc-obs-line"><span class="rc-obs-label">' . $text{'obs_server'} . '</span> <code class="rc-obs-server">' .
             &html_escape(restreamconf_incoming_endpoint($data, $input)) . '</code> ' . rc_copy_button('rc-obs-server') . '</div>' .
             '<div class="rc-obs-line"><span class="rc-obs-label">' . $text{'obs_key'} . '</span> <code class="rc-obs-key">stream</code> ' . rc_copy_button('rc-obs-key') .
             ' <span class="rc-hint">' . $text{'obs_key_hint'} . '</span></div></td>';
    $html .= '<td class="rc-live-cell" data-input-id="' . rc_attr($input->{'id'}) . '"><span class="rc-hint">…</span></td>';
    $html .= '<td class="rc-row-tools">' . rc_button('rc-remove-input', $text{'btn_remove'}, rc_icon('fa-trash', '🗑️'), $text{'btn_remove_input'}) . '</td>';
    return $html . '</tr>';
}

sub rc_preset_select {
    my ($row, $url) = @_;
    my $current = restreamconf_preset_for_url($url);
    my $html = '<select class="rc-preset" aria-label="' . rc_attr($text{'preset_label'}) . '" title="' . rc_attr($text{'preset_label'}) . '">';
    $html .= '<option value="" data-url="">' . &html_escape($text{'preset_custom'}) . '</option>';
    foreach my $preset (restreamconf_presets()) {
        $html .= '<option value="' . rc_attr($preset->{'id'}) . '" data-url="' . rc_attr($preset->{'url'}) . '"' .
                 ($current eq $preset->{'id'} ? ' selected' : '') . '>' . &html_escape($preset->{'label'}) . '</option>';
    }
    return $html . '</select>';
}

sub rc_protocol_label {
    my ($url) = @_;
    return ($url || '') =~ /^(rtmps?|icecasts?):\/\//i ? uc($1) : '—';
}

sub rc_stream_row_html {
    my ($row, $group_id, $stream) = @_;
    my $enabled = defined($stream->{'enabled'}) ? $stream->{'enabled'} : 1;
    my $icecast = restreamconf_is_icecast_url($stream->{'url'});
    my $html = '<tr class="rc-stream-row' . ($icecast ? ' rc-icecast' : '') . '" data-row="' . rc_attr($row) . '" data-stream-id="' . rc_attr($stream->{'id'}) . '">';
    $html .= '<td class="rc-center">' . &ui_hidden("id_$row", $stream->{'id'}) . &ui_hidden("group_$row", $group_id) .
             rc_switch("enabled_$row", $enabled, $text{'stream_enabled_title'}) . '</td>';
    $html .= '<td><span class="rc-name-with-badges">' . rc_text_input("name_$row", $stream->{'name'}, 16) .
             ' <span class="rc-status"></span><span class="rc-dest-live"></span></span></td>';
    $html .= '<td>' . rc_select("input_$row", $stream->{'input_id'}, rc_input_options()) . '</td>';
    $html .= '<td><span class="rc-protocol" title="' . rc_attr($text{'protocol_auto'}) . '">' . &html_escape(rc_protocol_label($stream->{'url'})) . '</span>' .
             '<label class="rc-audio" title="' . rc_attr($text{'audio_label'}) . '"><span class="sr-only">' . $text{'audio_label'} . '</span>' .
             rc_select("audio_$row", $stream->{'audio'} || 'mp3_128', restreamconf_audio_formats()) . '</label></td>';
    $html .= '<td><span class="rc-url-cell">' . rc_preset_select($row, $stream->{'url'}) . rc_text_input("url_$row", $stream->{'url'}, 38, 'placeholder="rtmp://server/app"') . '</span></td>';
    $html .= '<td><span class="rc-secret"><input type="password" name="key_' . rc_attr($row) . '" value="' . rc_attr($stream->{'key'}) .
             '" size="22" autocomplete="new-password" spellcheck="false"' .
             ($icecast ? ' placeholder="' . rc_attr($text{'js_placeholder_password'}) . '"' : '') . '>' .
             rc_button('rc-reveal', '', rc_icon('fa-eye', '👁'), $text{'btn_show_key'}, 'aria-pressed="false"') . '</span></td>';
    $html .= '<td class="rc-row-tools">' . rc_button('rc-remove-stream', $text{'btn_remove'}, rc_icon('fa-trash', '🗑️'), $text{'btn_remove_stream'}) . '</td>';
    return $html . '</tr>';
}

sub rc_stream_table_head {
    return '<table class="table table-condensed ui_table rc-table rc-stream-table"><thead><tr><th>' . $text{'col_enabled'} . '</th><th>' . $text{'col_name'} .
           '</th><th>' . $text{'col_input'} . '</th><th>' . $text{'col_protocol'} . '</th><th>' . $text{'col_url'} .
           '</th><th>' . $text{'col_key'} . '</th><th>' . $text{'col_actions'} . '</th></tr></thead><tbody>';
}

sub rc_group_html {
    my ($index, $group, $group_streams, $row_ref) = @_;
    my $html = '<div class="ui_table rc-group" data-group-index="' . rc_attr($index) . '" data-group-id="' . rc_attr($group->{'id'}) . '">';
    $html .= '<div class="rc-group-summary">';
    $html .= '<span class="rc-group-heading"><button type="button" class="btn btn-link btn-xs rc-toggle" aria-expanded="false" title="' . rc_attr($text{'btn_toggle_group'}) . '">' .
             rc_icon('fa-angle-right', '▸') . '</button>' . rc_switch("group_enabled_$index", $group->{'enabled'}, $text{'group_enabled_title'}) .
             '<span class="rc-group-title" role="button" tabindex="0"></span><span class="rc-status"></span></span>';
    $html .= '<span class="rc-group-tools">' . rc_button('rc-edit-group', $text{'btn_edit'}, rc_icon('fa-pencil', '✏️'), $text{'btn_edit_group'}) .
             rc_button('rc-add-stream', $text{'btn_add_stream'}, rc_icon('fa-plus', '➕'), $text{'btn_add_stream_title'}) .
             rc_button('rc-remove-group', $text{'btn_remove'}, rc_icon('fa-trash', '🗑️'), $text{'btn_remove_group'}) . '</span>';
    $html .= '</div><div class="rc-group-body">';
    $html .= &ui_hidden("group_id_$index", $group->{'id'});
    $html .= '<div class="rc-group-fields"><label><b>' . $text{'group_name'} . '</b> ' . rc_text_input("group_name_$index", $group->{'name'}, 28) . '</label></div>';
    $html .= rc_stream_table_head();
    foreach my $stream (@{$group_streams}) {
        $html .= rc_stream_row_html(${$row_ref}++, $group->{'id'}, $stream);
    }
    $html .= '</tbody></table></div></div>';
    return $html;
}

my $js_text = restreamconf_js_text();
print '<style>' . restreamconf_read_module_file('restreamconf.css') . '</style>';

print '<div id="rc-root" class="rc-shell" data-app="' . rc_attr(restreamconf_application()) . '">';
print &ui_form_start('save.cgi', 'post', undef, 'id="rc-form"');
print '<p class="rc-intro">' . $text{'index_intro'} . '</p>';
print rc_result_banner() if ($in{'saved'});
print restreamconf_deps_notice_html();
print rc_service_controls();
print '<div id="rc-live-source" data-url="' . rc_attr(($gconfig{'webprefix'} || '') . '/' . ($module_name || 'restreamconf') . '/status.cgi') . '" hidden></div>';

# Inputs, with their live status
print '<section class="rc-section">';
print '<div class="rc-section-title"><h3>' . rc_icon('fa-sign-in', '📥') . ' ' . $text{'incoming_title'} . '</h3><div class="rc-toolbar">' .
      rc_button('rc-add-input', $text{'btn_add_input'}, rc_icon('fa-plus', '➕'), $text{'btn_add_input_title'}) . '</div></div>';
print '<table class="table table-condensed ui_table rc-table rc-input-table"><thead><tr><th>' . $text{'col_name'} . '</th><th>' . $text{'col_host'} . '</th><th>' . $text{'col_port'} .
      '</th><th>' . $text{'col_obs'} . '</th><th>' . $text{'col_live'} . '</th><th>' . $text{'col_actions'} . '</th></tr></thead><tbody id="rc-inputs">';
for (my $i = 0; $i < @inputs; $i++) {
    print rc_input_row_html($i, $inputs[$i]);
}
print '</tbody></table>';
print &ui_hidden('input_rows', scalar(@inputs));
print '<p class="rc-hint rc-live-updated"></p>';
print '</section>';

# Destinations
print '<section class="rc-section">';
print '<div class="rc-section-title"><h3>' . rc_icon('fa-share-alt', '📡') . ' ' . $text{'destinations_title'} . '</h3><div class="rc-toolbar">' .
      rc_button('rc-add-group', $text{'btn_add_group'}, rc_icon('fa-plus', '➕'), $text{'btn_add_group_title'}) . '</div></div>';
print '<p class="rc-intro rc-hint">' . $text{'destinations_intro'} . '</p>';
print '<div id="rc-groups">';
my $stream_row = 0;
for (my $i = 0; $i < @groups; $i++) {
    print rc_group_html($i, $groups[$i], $streams_by_group{$groups[$i]->{'id'}} || [], \$stream_row);
}
print '</div>';
print &ui_hidden('group_rows', scalar(@groups));
print &ui_hidden('rows', $stream_row);
print '</section>';

print '<div class="rc-actions"><span class="rc-unsaved" role="status">' . $text{'unsaved_changes'} . '</span><span class="rc-form-error" role="alert"></span>' .
      '<button type="submit" name="apply" value="1" class="btn btn-success ui_submit rc-btn rc-primary" title="' . rc_attr($text{'btn_save_apply_title'}) . '">' . rc_icon('fa-check', '✔') . ' ' . $text{'btn_save_apply'} . '</button> ' .
      '<button type="submit" name="save" value="1" class="btn btn-default ui_submit rc-btn" title="' . rc_attr($text{'btn_save_title'}) . '">' . rc_icon('fa-save', '💾') . ' ' . $text{'btn_save'} . '</button></div>';
print &ui_form_end();

# Templates cloned by restreamconf.js for new rows and groups.
my $tpl_row = $TPL_ROW;
print '<template id="rc-tpl-input">' . rc_input_row_html($TPL_ROW, { id => $TPL_ID, name => '', incoming_host => '', incoming_port => '' }) . '</template>';
print '<template id="rc-tpl-stream">' . rc_stream_row_html($TPL_ROW, $TPL_GROUP, { id => $TPL_ID, enabled => 1 }) . '</template>';
print '<template id="rc-tpl-group">' . rc_group_html($TPL_ROW, { id => $TPL_GROUP, enabled => 1, name => '' }, [], \$tpl_row) . '</template>';
print '</div>';

print '<script>window.RC_TEXT = ' . $js_text . ';' . restreamconf_read_module_file('restreamconf.js') . '</script>';

&ui_print_footer('/', $text{'index_return'});
