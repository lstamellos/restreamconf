# restreamconf

A Webmin/Virtualmin GPL module for configuring multiple incoming RTMP ingest ports and multiple outgoing RTMP/RTMPS restream destinations.

## What the module does

- Accepts one or more incoming RTMP streams (for example from OBS), each on its own public port.
- Restreams each input to any number of RTMP or RTMPS destinations (YouTube, Facebook Live, Twitch, Kick or any custom server), organised in groups that can be switched on and off together.
- Runs the restreamer as its own isolated nginx process, started at boot through a systemd service, without touching the host web server or any Virtualmin website.
- Sends RTMPS destinations through module-owned stunnel4 TLS tunnels.
- Shows live status (signal received, bitrate, resolution, codecs, uptime) and lets you start, stop or restart the restreamer.
- Is available in English and Greek, and adds a System Settings link and a dashboard section to Virtualmin.

## Using the configuration page

Everything needed day to day is on one page. The controls use the Webmin theme's own buttons, tables and messages, so they follow the light and dark palettes of Authentic and other themes. On/off settings are switches.

**Restreamer bar.** At the top: whether the restreamer is running, with **Start**, **Restart** and **Stop** buttons and a **Diagnostics** button that opens the detailed checks (`dashboard.cgi`). Stop also disables start at boot, so a stopped restreamer stays stopped after a reboot until you start it again.

**Incoming stream inputs.** Each input has a name, a public hostname and a unique RTMP port. The *Encoder (OBS) settings* column shows the Server URL and a stream key to enter in OBS, each with a copy button; any stream key name works. The *Live signal* column shows, refreshed every 5 seconds, whether the input is receiving and the bitrate, resolution, frame rate, codecs and uptime.

**Outgoing destinations.** Destinations are grouped. Each group header has an on/off switch, a coloured status (for example *2/3 active*) and buttons to edit the group, add a destination or remove the group; click the group name to expand it. Enabled groups start expanded. For each destination you choose:

- whether it is **enabled** (switch);
- the **input** it restreams;
- a **platform preset** (YouTube, YouTube RTMPS, Facebook Live, Twitch, Kick) that fills in the ingest URL, or *Custom URL*;
- the **stream URL**; the protocol (RTMP or RTMPS) is detected from the URL;
- the **stream key**, hidden by default, with a button to show it.

Each row shows one coloured status: *Active*, *Disabled*, *Group disabled*, *No URL* or *Will be removed*.

**Saving.** Fields are checked in the browser as you type (hostnames, ports, duplicate ports, URLs, unsafe characters) and saving is blocked until they are fixed. Any change shows an *unsaved changes* bar, and the browser warns before leaving the page. Removing an input, destination or group only marks it until you save, so it can be undone. **Save and apply** (the main button) saves and applies the configuration to the running restreamer; **Save only** writes the files without restarting anything. After saving, a banner on the same page lists what was done and highlights any failure. Stream keys are masked in every message and monitoring view.

## Live monitoring

The isolated nginx also listens on `127.0.0.1:18080` (setting `stat_port`) and serves the nginx-rtmp `rtmp_stat` page there. It is reachable from the server itself only. `status.cgi` reads it and returns JSON for the *Live signal* column, and `dashboard.cgi` shows the same summary. Set `stat_port` to `0` to turn this off. Incoming ports may not use the statistics port or the local RTMPS tunnel ports.

nginx-rtmp reports what each input is receiving; it does not report whether each outgoing push is connected, so destinations show their configured state.

## Icecast audio output

A destination can also send the **audio only** of an input to an external Icecast server (internet radio). In a destination row choose the platform **Icecast (audio only)**, enter the address as `icecast://server:port/mountpoint` (for example `icecast://radio.example.com:8000/live.mp3`), and put the Icecast **source password** in the key field. Use `icecasts://` for a server that accepts sources over TLS, and `icecast://user@server:port/mount` if the source user is not `source`. The **audio format** list under the protocol offers:

| Format | Notes |
| --- | --- |
| MP3 128, 192 or 320 kbps | Default; plays in every player and browser |
| AAC (no re-encoding) | Passes the encoder's AAC audio through unchanged; almost no CPU |
| AAC 128 kbps | Re-encoded AAC |
| Opus 96 kbps (Ogg) | Efficient at low bitrates; modern players |
| Vorbis 128 kbps (Ogg) | For players that prefer Ogg Vorbis |

How it works: while an input is receiving, the isolated nginx starts `icecast-push.pl` for each enabled Icecast destination of that input (`exec_push`). It runs `ffmpeg` to take the audio from the local RTMP stream and encode it, and sends it to the Icecast server with HTTP PUT (Icecast 2.4 and later), falling back to the older SOURCE method for older servers. When the encoder stops, the sender stops and the mountpoint goes away; if the Icecast server restarts, the sender reconnects within a few seconds.

- **Requirements:** the `ffmpeg` package, and `libio-socket-ssl-perl` for `icecasts://`. Without ffmpeg, Save and apply reports it and leaves the Icecast destinations out.
- **Password safety:** the password is never written to the nginx configuration or a command line, so it does not show in `ps`. Each destination's settings are in `/var/lib/restreamconf/icecast/<id>.conf` (setting `icecast_dir`), readable only by root and the nginx worker group. The workers run as `nobody` (setting `worker_user`).
- **Status:** the destination row shows *On air*, *Not connected* (hover for the reason, such as a wrong password or a mountpoint in use) or *Waiting for the input*. If the server publishes `status-json.xsl`, which Icecast 2.4+ does by default, the listener count is shown too. Diagnostics lists each Icecast destination, and each one keeps a log in the same folder.
- **Limits:** Shoutcast servers are not supported, and song titles (now-playing metadata) are not sent. One mountpoint accepts one source, so publish one stream per input when it feeds an Icecast destination.

## Languages

All text is in `lang/en` and `lang/el` (Greek), with `config.info.el` for the module settings. Webmin picks the language from the user's or the system's language setting. Strings used by the page script are the `js_*` keys.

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
| `stunnel_service` | `stunnel4` | systemd service name of stunnel4 |
| `stunnel_conf` | `/etc/stunnel/conf.d/restreamconf.conf` | Generated stunnel4 client config for RTMPS upstreams |
| `local_rtmp_host` | `127.0.0.1` | Address the local RTMPS tunnels listen on |
| `local_rtmps_base_port` | `19350` | First localhost port used for RTMPS tunnel targets; legacy saved value `31935` is treated as `19350` |
| `application` | `live` | nginx RTMP application name |
| `nginx_service` | `nginx` | Deprecated compatibility setting; the host `nginx.service` is never restarted or reloaded |
| `nginx_unit` | `restreamconf-nginx` | systemd service that runs the isolated RTMP nginx master |
| `stat_port` | `18080` | Local-only port for live statistics; `0` disables them |
| `icecast_dir` | `/var/lib/restreamconf/icecast` | Settings, state and log of each Icecast destination |
| `ffmpeg_path` | empty (search `PATH`) | ffmpeg used for Icecast destinations |
| `worker_user` | `nobody` | User the nginx workers and Icecast senders run as (set when Icecast destinations exist) |
| `icecast_tls_verify` | `1` | Check the certificate of `icecasts://` servers; `0` accepts self-signed certificates |
| `deps_auto_install` | `1` | Install missing dependencies when the module is installed or upgraded; `0` turns it off |
| `deps_disable_system_nginx` | `1` | Disable the system `nginx.service` when this module installed the nginx package |

## nginx isolation model

The module writes a complete RTMP-only nginx configuration to `/etc/nginx/restreamconf/nginx.conf` and starts or reloads that configuration as a separate nginx master with its own PID file (`/run/restreamconf-nginx.pid`) and prefix directory (`/var/lib/restreamconf/nginx`). Its temporary directories (`client_body`, `proxy`, `fastcgi`, `uwsgi`, `scgi`) are also inside that prefix, so it never touches the host nginx directories under `/var/lib/nginx`. It does **not** edit `/etc/nginx/nginx.conf`, does **not** write any Virtualmin website/vhost files, and does **not** restart or reload the host web `nginx.service`. This keeps restreaming isolated from other websites on the same server.

The isolated process is launched with explicit `nginx -p /var/lib/restreamconf/nginx/ -c /etc/nginx/restreamconf/nginx.conf` arguments so its runtime prefix, PID, and logs stay separate from the host web nginx process. The standalone config includes `/etc/nginx/modules-enabled/*.conf` so Debian/Ubuntu dynamic nginx modules such as `libnginx-mod-rtmp` can still be loaded without copying or changing the host web nginx config. The host must have nginx built with the RTMP module, for example the `libnginx-mod-rtmp` package on Debian/Ubuntu systems that provide it.

Older releases generated `/etc/nginx/restreamconf/rtmp.conf` for use as a top-level include. Current releases leave that path as a harmless no-op module-owned file instead of editing `/etc/nginx/nginx.conf`; this avoids breaking a host nginx configuration that still has the legacy include while ensuring the host web nginx receives no RTMP configuration from this module.

The generated RTMP configuration creates one RTMP server listener for each configured incoming input. Each input has its own public hostname label and unique RTMP port, while all inputs use the configured application name. Every listener binds on IPv4 (`0.0.0.0`) and, by default, IPv6 (`[::]`). Keeping the public hostname label separate from the bind address avoids binding nginx to a DNS name that may resolve to the wrong address family or a non-local address, and the IPv6 listener prevents OBS from getting `ECONNREFUSED` when the hostname resolves to an AAAA record first. Outgoing destinations include an input selector so each restream can choose which incoming port feeds it.

## Multiple incoming inputs

The *Incoming stream inputs* section can define multiple RTMP ingest points. Each input stores a name, public hostname, and unique port. The first input is also written to the legacy `incoming_host` and `incoming_port` keys for backward compatibility, while all inputs are stored as `input=` records in the module stream database.

Each outgoing stream row has an **Input** selector. When service files are generated, nginx creates one RTMP `server` block per input port and only emits `push` directives for destinations assigned to that input. This lets one module instance accept multiple independent OBS ingest URLs and restream each one to a different set of destinations.

## Start at boot (systemd)

On systemd hosts, **Save and apply** writes `/etc/systemd/system/restreamconf-nginx.service` (name configurable with `nginx_unit`), enables it and starts or reloads the isolated RTMP nginx master through it, so restreaming comes back after a reboot. The unit uses the same `-p`/`-c` arguments and PID file as before, restarts on failure (for example when DNS for a push destination is not ready yet at boot) and never touches the host `nginx.service`. A master that an older module version started outside systemd is stopped once and taken over by the unit. When RTMPS destinations are enabled, `stunnel4` is also enabled at boot. Removing the module disables and deletes the unit.

Debian/Ubuntu `modules-enabled` snippets load modules with relative paths (`load_module modules/ngx_rtmp_module.so;`), which nginx resolves against the `-p` prefix. The module therefore links `<nginx_prefix>/modules` to the system nginx modules directory. The IPv6 listener is skipped automatically when the kernel has IPv6 disabled.

## RTMPS handling

nginx RTMP pushes plain RTMP directly. For RTMPS destinations, this module creates one local stunnel4 client listener per enabled RTMPS output. nginx pushes the incoming stream to `rtmp://127.0.0.1:<local-port>/<remote-path>`, preserving the remote RTMPS path and stream key. stunnel4 accepts that local RTMP connection and connects to the remote RTMPS host using TLS with SNI.

When applying enabled RTMPS outputs, the module reloads or starts only the isolated RTMP nginx master, then stops `stunnel4`, releases any stale listeners still bound to the module-owned local tunnel ports, and then starts `stunnel4`; this avoids `Address already in use` failures from orphaned stunnel processes. Inactive RTMPS outputs, including outputs inside disabled groups, are saved but do not receive nginx push directives or stunnel4 service entries until both their group and their individual row are re-enabled. When no enabled RTMPS outputs exist, the module removes its generated stunnel4 file and does not start `stunnel4`, so Ubuntu/Debian stunnel does not try to start an empty configuration in inetd mode. If `stunnel4` is still running or in a *failed* state from earlier, it is stopped and the failed state is cleared, unless other `.conf` files exist in `/etc/stunnel` (then it is left alone).

On Ubuntu/Debian, the default stunnel4 package reads snippets from `/etc/stunnel/conf.d` through `/etc/stunnel/stunnel.conf`. The module therefore writes its generated snippet to `/etc/stunnel/conf.d/restreamconf.conf` and removes the older module-owned `/etc/stunnel/restreamconf.conf` file when it can identify the managed header. The generated snippet intentionally does not set `pid =`; the package-managed top-level `stunnel4` service must keep ownership of its daemon pid file so service restarts stop the old listener before binding the same local tunnel ports again.

## Installation

From a Webmin modules directory, install this repository as a standard Webmin module or package it as a `.wbm.gz` archive:

```bash
tar czf /tmp/restreamconf.wbm.gz --exclude=.git restreamconf
```

Then install `/tmp/restreamconf.wbm.gz` via **Webmin Configuration → Webmin Modules**. Each GitHub release also has a ready-made `restreamconf.wbm.gz`.

Requirements: nginx with the RTMP module (`libnginx-mod-rtmp` on Debian/Ubuntu); `ffmpeg` for Icecast destinations; `stunnel4` for RTMPS destinations; `libio-socket-ssl-perl` for `icecasts://`. On Debian/Ubuntu the module installs what is missing for you (see below).

### Automatic dependency installation

When the module is installed or upgraded, `postinstall.pl` checks for `nginx`, `libnginx-mod-rtmp`, `ffmpeg`, `stunnel4` and `libio-socket-ssl-perl` and installs only the ones that are missing with `apt-get`. The same check and an **Install missing packages** button are under **Diagnostics** (`deps.cgi`), and the configuration page warns when nginx or its RTMP module is missing. A local Icecast server is not needed: Icecast destinations send to external servers.

The installation is built to be safe on a server that already runs other web software (Apache, or an nginx serving Discourse or PeerTube):

- Nothing that is installed is upgraded (`apt-get --no-upgrade`). If the RTMP module needs a different nginx than the one installed, for example nginx from nginx.org, the installation stops with the apt message and changes nothing.
- No running service is started, stopped, reloaded or restarted. While apt runs, a temporary `/usr/sbin/policy-rc.d` stops the package scripts from starting nginx or stunnel4, and `needrestart` is told not to restart anything. An existing `policy-rc.d` is left as it is.
- The module only needs the nginx **program**: it runs its own isolated nginx on the RTMP port and `127.0.0.1:18080`, never on port 80 or 443. If this run installed the nginx package, the system `nginx.service` is therefore disabled and stopped, so it cannot take port 80 from Apache at the next boot. If the web ports are in use, the new package's `default` site is also removed. An nginx that was already installed is not touched at all. Set `deps_disable_system_nginx=0` to keep the new nginx enabled.
- When everything is present nothing runs, so upgrades are quick and repeatable. Set `deps_auto_install=0` to turn the automatic installation off; the button still works.
- **Supported systems:** Debian and Ubuntu (and other apt-based distributions that Webmin reports as `debian-linux`). `module.info` sets `os_support=debian-linux`, so Webmin does not offer the module on RPM-based or other systems. The package names and the install safeguards above are apt-specific.

**Port conflicts.** Save and apply, and Diagnostics, check that the incoming RTMP ports, the statistics port and the local RTMPS tunnel ports are not already used by another program, and name the program and its pid. Only warnings are given; nothing is stopped.

### Upgrading

After installing a new version, open the module and press **Save and apply** once. This regenerates the nginx configuration (adding the statistics listener), creates and enables the `restreamconf-nginx` systemd service, and moves a restreamer that was started by an older version under that service. When upgrading from 0.2.1 or earlier, also give the host nginx directories back to the web server user once, for example `chown -R www-data:root /var/lib/nginx/{body,fastcgi,proxy,scgi,uwsgi}` (see 0.2.2 below).

## Monitoring

The module includes `dashboard.cgi` for a standalone monitoring view and `virtual_feature.pl` `theme_sections` integration for Virtualmin's dashboard/theme area. The dashboard diagnostics section checks whether the isolated RTMP nginx config loads, whether the incoming port has listener PIDs, what stunnel4 RTMPS forwarding action is generated, and which local tunnel ports are used. The monitoring output lists:

- every incoming RTMP ingest endpoint with its configured hostname, unique port, and application path;
- each outgoing stream group as enabled or disabled;
- each active outgoing stream as active;
- each individually disabled or group-disabled outgoing stream as inactive;
- the isolated RTMP nginx master state (read from its PID file) and the stunnel4 service state when available through `systemctl`.

Stream keys are masked in every monitoring view (configuration page, module dashboard and the Virtualmin dashboard section).

## Changelog

### 0.3.0

- The module is now limited to Debian/Ubuntu (`os_support=debian-linux`).
- The module installs its missing dependencies (nginx with the RTMP module, ffmpeg, stunnel4, libio-socket-ssl-perl) when it is installed or upgraded on Debian/Ubuntu, or from a button under Diagnostics. It does not upgrade or restart anything, and it keeps a newly installed system nginx from taking port 80 from Apache or another web server.
- Warnings when another program already uses an incoming RTMP port, the statistics port or a local RTMPS tunnel port.

### 0.2.3

- Fixes: when no RTMPS destination is enabled, `stunnel4` is now stopped and its failed state cleared on **Save and apply**, instead of failing because its configuration no longer exists.

### 0.2.2

- Fixes: the restreamer's nginx took ownership of the host nginx temporary directories (for example `/var/lib/nginx`), so websites on the same server failed or sent truncated files. It now uses its own directories under its prefix. After upgrading, press **Save and apply**, then give the host directories back to the web server user once, for example `chown -R www-data:root /var/lib/nginx/{body,fastcgi,proxy,scgi,uwsgi}`.

### 0.2.1

- Icecast: the configuration page and its error messages now show how to use a source user other than `source` (`icecast://user@server:port/mountpoint`), and Diagnostics shows the source user of each Icecast destination.

### 0.2

- New single-page configuration screen that uses the Webmin theme's own controls (light and dark palettes), with switches for groups and destinations: hidden stream keys, platform presets, automatic protocol detection, coloured status, group on/off switches, undo for removals, unsaved-changes warning, in-browser validation, OBS settings with copy buttons, and results shown on the same page.
- Start, Stop and Restart controls, and a live signal column per input from nginx-rtmp statistics; detailed checks are under Diagnostics.
- Icecast audio output to external servers: MP3, AAC, Opus or Vorbis, with connection state and listener count; the source password never appears in the nginx configuration or in `ps`.
- Greek translation.
- The isolated nginx runs as the `restreamconf-nginx` systemd service and starts at boot.
- Fixes: the isolated nginx could not load the RTMP module on Debian/Ubuntu, its prefix directory was not created on fresh installs, and it failed on hosts with IPv6 disabled.
- Fixes: monitoring showed the host `nginx.service` instead of the restreamer, stream keys were shown in clear text, applying could kill unrelated processes on the tunnel ports, and the Virtualmin plugin could not load its library.
- Other save and validation fixes; see the pull request for details.

### 0.1

- First version.

