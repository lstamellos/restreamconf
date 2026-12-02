# restreamconf

A Webmin/Virtualmin GPL module for configuring multiple incoming RTMP ingest ports and multiple outgoing RTMP/RTMPS restream destinations.

## What the module does

- Provides a Virtualmin/Webmin configuration page for:
  - multiple public incoming RTMP ingest points, each with its own configurable listening port;
  - multiple outgoing RTMP or RTMPS stream entries;
  - outgoing stream groups displayed as accordions that can be enabled or disabled together;
  - per-entry enable/disable state within each group;
  - stream URLs with explicit ports when needed;
  - separate stream keys, which are appended to the URL only when provided.
- Writes a generated nginx RTMP configuration file with one listener per configured incoming input port.
- Forwards enabled RTMPS destinations through module-owned stunnel4 TLS tunnels.
- Adds Virtualmin integration hooks for:
  - a System Settings link;
  - a dashboard/theme monitoring section showing incoming stream details plus every configured outgoing stream, including inactive entries.

## Generated files

Defaults are stored in `config` and can be changed from Webmin module configuration:

| Setting | Default | Purpose |
| --- | --- | --- |
| `streams_file` | `/etc/webmin/restreamconf/streams.conf` | Module stream database |
| `nginx_conf` | `/etc/nginx/restreamconf/nginx.conf` | Generated standalone RTMP-only nginx config |
| `nginx_main_conf` | `/etc/nginx/nginx.conf` | Deprecated compatibility setting; the module no longer writes to the host nginx config |
| `manage_nginx_include` | `0` | Deprecated compatibility setting; host nginx includes are always disabled |
| `nginx_isolated` | `1` | Compatibility setting; restreaming always runs in its own standalone nginx master |
| `nginx_pid` | `/run/restreamconf-nginx.pid` | PID file for the isolated RTMP-only nginx master |
| `nginx_prefix` | `/var/lib/restreamconf/nginx` | Working prefix directory passed to the isolated nginx master with `nginx -p` |
| `nginx_error_log` | `/var/log/restreamconf/nginx-error.log` | Error log used by the isolated RTMP-only nginx master |
| `incoming_host` | system hostname | Default public hostname used for the first incoming RTMP input and legacy configuration |
| `listen_ipv6` | `1` | Also generate an IPv6 RTMP listener so hostnames with AAAA records work from OBS |
| `stunnel_conf` | `/etc/stunnel/conf.d/restreamconf.conf` | Generated stunnel4 client config for RTMPS upstreams |
| `local_rtmps_base_port` | `19350` | First localhost port used for RTMPS tunnel targets; legacy saved value `31935` is treated as `19350` |
| `application` | `live` | nginx RTMP application name |
| `nginx_unit` | `restreamconf-nginx` | systemd service that runs the isolated RTMP nginx master |

## nginx isolation model

The module writes a complete RTMP-only nginx configuration to `/etc/nginx/restreamconf/nginx.conf` and starts or reloads that configuration as a separate nginx master with its own PID file (`/run/restreamconf-nginx.pid`) and prefix directory (`/var/lib/restreamconf/nginx`). It does **not** edit `/etc/nginx/nginx.conf`, does **not** write any Virtualmin website/vhost files, and does **not** restart or reload the host web `nginx.service`. This keeps restreaming isolated from other websites on the same server.

The isolated process is launched with explicit `nginx -p /var/lib/restreamconf/nginx/ -c /etc/nginx/restreamconf/nginx.conf` arguments so its runtime prefix, PID, and logs stay separate from the host web nginx process. The standalone config includes `/etc/nginx/modules-enabled/*.conf` so Debian/Ubuntu dynamic nginx modules such as `libnginx-mod-rtmp` can still be loaded without copying or changing the host web nginx config. The host must have nginx built with the RTMP module, for example the `libnginx-mod-rtmp` package on Debian/Ubuntu systems that provide it.

Older releases generated `/etc/nginx/restreamconf/rtmp.conf` for use as a top-level include. Current releases leave that path as a harmless no-op module-owned file instead of editing `/etc/nginx/nginx.conf`; this avoids breaking a host nginx configuration that still has the legacy include while ensuring the host web nginx receives no RTMP configuration from this module.

The generated RTMP configuration creates one RTMP server listener for each configured incoming input. Each input has its own public hostname label and unique RTMP port, while all inputs use the configured application name. Every listener binds on IPv4 (`0.0.0.0`) and, by default, IPv6 (`[::]`). Keeping the public hostname label separate from the bind address avoids binding nginx to a DNS name that may resolve to the wrong address family or a non-local address, and the IPv6 listener prevents OBS from getting `ECONNREFUSED` when the hostname resolves to an AAAA record first. Outgoing destinations include an input selector so each restream can choose which incoming port feeds it.

## Multiple incoming inputs

The Incoming tab can define multiple RTMP ingest points. Each input stores a name, public hostname, and unique port. The first input is also written to the legacy `incoming_host` and `incoming_port` keys for backward compatibility, while all inputs are stored as `input=` records in the module stream database.

Each outgoing stream row has an **Input** selector. When service files are generated, nginx creates one RTMP `server` block per input port and only emits `push` directives for destinations assigned to that input. This lets one module instance accept multiple independent OBS ingest URLs and restream each one to a different set of destinations.

## Start at boot (systemd)

On systemd hosts, **Save and apply** writes `/etc/systemd/system/restreamconf-nginx.service` (name configurable with `nginx_unit`), enables it and starts or reloads the isolated RTMP nginx master through it, so restreaming comes back after a reboot. The unit uses the same `-p`/`-c` arguments and PID file as before, restarts on failure (for example when DNS for a push destination is not ready yet at boot) and never touches the host `nginx.service`. A master that an older module version started outside systemd is stopped once and taken over by the unit. When RTMPS destinations are enabled, `stunnel4` is also enabled at boot. Removing the module disables and deletes the unit.

Debian/Ubuntu `modules-enabled` snippets load modules with relative paths (`load_module modules/ngx_rtmp_module.so;`), which nginx resolves against the `-p` prefix. The module therefore links `<nginx_prefix>/modules` to the system nginx modules directory. The IPv6 listener is skipped automatically when the kernel has IPv6 disabled.

## RTMPS handling

nginx RTMP pushes plain RTMP directly. For RTMPS destinations, this module creates one local stunnel4 client listener per enabled RTMPS output. nginx pushes the incoming stream to `rtmp://127.0.0.1:<local-port>/<remote-path>`, preserving the remote RTMPS path and stream key. stunnel4 accepts that local RTMP connection and connects to the remote RTMPS host using TLS with SNI.

When applying enabled RTMPS outputs, the module reloads or starts only the isolated RTMP nginx master, then stops `stunnel4`, releases any stale listeners still bound to the module-owned local tunnel ports, and then starts `stunnel4`; this avoids `Address already in use` failures from orphaned stunnel processes. Inactive RTMPS outputs, including outputs inside disabled groups, are saved but do not receive nginx push directives or stunnel4 service entries until both their group and their individual row are re-enabled. When no enabled RTMPS outputs exist, the module removes its generated stunnel4 file and skips restarting `stunnel4` so Ubuntu/Debian stunnel does not try to start an empty configuration in inetd mode.

On Ubuntu/Debian, the default stunnel4 package reads snippets from `/etc/stunnel/conf.d` through `/etc/stunnel/stunnel.conf`. The module therefore writes its generated snippet to `/etc/stunnel/conf.d/restreamconf.conf` and removes the older module-owned `/etc/stunnel/restreamconf.conf` file when it can identify the managed header. The generated snippet intentionally does not set `pid =`; the package-managed top-level `stunnel4` service must keep ownership of its daemon pid file so service restarts stop the old listener before binding the same local tunnel ports again.

## Installation

From a Webmin modules directory, install this repository as a standard Webmin module or package it as a `.wbm.gz` archive:

```bash
tar czf /tmp/restreamconf.wbm.gz --exclude=.git restreamconf
```

Then install `/tmp/restreamconf.wbm.gz` via **Webmin Configuration → Webmin Modules**.

## Monitoring

The module includes `dashboard.cgi` for a standalone monitoring view and `virtual_feature.pl` `theme_sections` integration for Virtualmin's dashboard/theme area. The dashboard diagnostics section checks whether the isolated RTMP nginx config loads, whether the incoming port has listener PIDs, what stunnel4 RTMPS forwarding action is generated, and which local tunnel ports are used. The monitoring output lists:

- every incoming RTMP ingest endpoint with its configured hostname, unique port, and application path;
- each outgoing stream group as enabled or disabled;
- each active outgoing stream as active;
- each individually disabled or group-disabled outgoing stream as inactive;
- the isolated RTMP nginx master state (read from its PID file) and the stunnel4 service state when available through `systemctl`.

Stream keys are masked in every monitoring view (module dashboard, Monitoring tab and the Virtualmin dashboard section).
