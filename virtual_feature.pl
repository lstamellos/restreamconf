# virtual_feature.pl - Virtualmin integration hooks for restreamconf.

# Virtualmin loads plugins from its own directory, so the library must be
# found through @INC (which includes this module's directory), not './'.
require 'restreamconf-lib.pl';

sub feature_name
{
    return $text{'feature_name'};
}

sub feature_label
{
    return $text{'feature_label'};
}

sub feature_suitable
{
    return 1;
}

sub feature_check
{
    return undef;
}

# Restreaming is configured server-wide, so the per-domain feature hooks are
# no-ops. They must exist so that enabling the feature on a domain does not fail.
sub feature_setup
{
    return 1;
}

sub feature_modify
{
    return 1;
}

sub feature_delete
{
    return 1;
}

sub feature_validate
{
    return undef;
}

sub feature_clash
{
    return undef;
}

sub feature_depends
{
    return undef;
}

sub settings_links
{
    return ( { 'link' => '/restreamconf/index.cgi',
               'title' => $text{'index_title'},
               'icon' => '/restreamconf/images/icon.gif',
               'cat' => 'services' } );
}

sub theme_sections
{
    my $data = restreamconf_read_config();
    my $nginx = restreamconf_isolated_nginx_status();
    my $stunnel_service = restreamconf_safe_service_name($config{'stunnel_service'} || 'stunnel4', 'stunnel4');
    my $stunnel = restreamconf_service_active($stunnel_service);
    my $html = '<div><b>' . $text{'dash_nginx'} . ':</b> ' . &html_escape($nginx) .
               ' &nbsp; <b>' . &html_escape($stunnel_service) . ':</b> ' . &html_escape($stunnel) . '</div>';
    $html .= restreamconf_render_status_table($data);
    $html .= '<p><a href="/restreamconf/dashboard.cgi">' . $text{'feature_monitor_link'} . '</a></p>';
    return ( { 'title' => $text{'feature_section_title'},
               'html' => $html,
               'status' => 1,
               'for_master' => 1,
               'for_reseller' => 0,
               'for_owner' => 0 } );
}

1;
