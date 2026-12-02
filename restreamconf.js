(function() {
  'use strict';
  var root = document.getElementById('rc-root');
  if (!root || root.getAttribute('data-ready')) return;
  root.setAttribute('data-ready', '1');
  var T = window.RC_TEXT || {};

  function t(key, vars) {
    var value = T[key] || key;
    Object.keys(vars || {}).forEach(function(name) { value = value.split('{' + name + '}').join(vars[name]); });
    return value;
  }
  function qs(selector, scope) { return (scope || root).querySelector(selector); }
  function qsa(selector, scope) { return Array.prototype.slice.call((scope || root).querySelectorAll(selector)); }
  function field(scope, prefix) { return qs('[name^="' + prefix + '"]', scope); }
  function val(scope, prefix) { var el = field(scope, prefix); return el ? String(el.value || '').trim() : ''; }
  function counter(name) { return qs('input[name="' + name + '"]'); }
  function uniqueId(prefix) { return prefix + '_' + Date.now() + '_' + Math.floor(Math.random() * 100000); }

  function fromTemplate(id, replacements) {
    var html = document.getElementById(id).innerHTML;
    Object.keys(replacements).forEach(function(key) { html = html.split(key).join(replacements[key]); });
    var holder = document.createElement(id === 'rc-tpl-group' ? 'div' : 'tbody');
    holder.innerHTML = html.trim();
    return holder.firstElementChild;
  }
  function nextIndex(name) { var el = counter(name); var index = Number(el.value || 0); el.value = index + 1; return String(index); }

  // Tabs
  function activateTab(name) {
    qsa('.rc-tab').forEach(function(tab) { tab.setAttribute('aria-selected', tab.getAttribute('data-tab') === name ? 'true' : 'false'); });
    qsa('.rc-tab-panel').forEach(function(panel) { panel.classList.toggle('rc-active', panel.id === 'rc-panel-' + name); });
    var hidden = counter('tab');
    if (hidden) hidden.value = name;
  }

  // Inputs
  function inputRows() { return qsa('.rc-input-row'); }
  function currentInputOptions() {
    var options = [];
    inputRows().forEach(function(row) {
      if (row.classList.contains('rc-deleted')) return;
      var name = val(row, 'input_name_'), host = val(row, 'input_host_'), port = val(row, 'input_port_');
      if (!name && !host && !port) return;
      options.push({ value: field(row, 'input_id_').value, label: (name || t('input_default_name')) + ' (' + (port || '-') + ')' });
    });
    return options;
  }
  function refreshInputSelects() {
    var options = currentInputOptions();
    qsa('select[name^="input_"]').forEach(function(select) {
      var selected = select.value;
      select.innerHTML = '';
      options.forEach(function(option) {
        var el = document.createElement('option');
        el.value = option.value;
        el.textContent = option.label;
        select.appendChild(el);
      });
      if (options.some(function(option) { return option.value === selected; })) select.value = selected;
    });
  }
  function updateEndpoint(row) {
    var code = qs('.rc-obs-server', row);
    if (code) code.textContent = 'rtmp://' + (val(row, 'input_host_') || t('placeholder_host')) + ':' + (val(row, 'input_port_') || '1935') + '/' + (root.getAttribute('data-app') || 'live');
  }
  function addInput() {
    markDirty();
    var index = nextIndex('input_rows');
    var row = fromTemplate('rc-tpl-input', { '__ROW__': index, '__ID__': uniqueId('input') });
    qs('#rc-inputs').appendChild(row);
    updateEndpoint(row);
    refreshInputSelects();
    field(row, 'input_name_').focus();
  }

  // Streams and groups
  function rowHasContent(row) { return !row.classList.contains('rc-deleted') && !!(val(row, 'name_') || val(row, 'url_') || val(row, 'key_')); }
  function rowIsActive(row, groupEnabled) {
    var enabled = field(row, 'enabled_');
    return !!(groupEnabled && enabled && enabled.checked && val(row, 'url_'));
  }
  function setBadge(el, text) { if (el) el.textContent = text; }
  // One coloured status per row/group: live (green), warn (amber), off (grey).
  function setStatus(el, kind, text) {
    if (!el) return;
    el.className = 'rc-status rc-st-' + kind;
    el.textContent = text;
  }
  function groupEnabled(group) { var el = field(group, 'group_enabled_'); return !el || el.checked; }
  function rowStatus(row, enabled) {
    if (row.classList.contains('rc-deleted')) return ['off', t('status_removed')];
    if (!(field(row, 'enabled_') || {}).checked) return ['off', t('status_disabled')];
    if (!val(row, 'url_')) return ['warn', t('status_no_url')];
    if (!enabled) return ['warn', t('status_group_off')];
    return ['live', t('status_active')];
  }
  function updateGroup(group) {
    if (!group) return;
    var enabled = groupEnabled(group);
    var rows = qsa('.rc-stream-row', group);
    rows.forEach(function(row) {
      var status = rowStatus(row, enabled);
      setStatus(qs('.rc-status', row), status[0], status[1]);
    });
    var filled = rows.filter(rowHasContent);
    var active = filled.filter(function(row) { return rowIsActive(row, enabled); }).length;
    var summary = qs('.rc-group-summary', group);
    setBadge(qs('.rc-group-title', summary), val(group, 'group_name_') || t('new_group', { n: Number(group.getAttribute('data-group-index')) + 1 }));
    var counts = t('active_count', { active: active, total: filled.length });
    if (!enabled) setStatus(qs('.rc-status', summary), 'off', t('status_group_disabled') + ' \u00b7 ' + counts);
    else if (!filled.length) setStatus(qs('.rc-status', summary), 'off', t('status_empty'));
    else setStatus(qs('.rc-status', summary), active ? 'live' : 'warn', counts);
  }
  function setGroupOpen(group, open) {
    group.classList.toggle('rc-open', open);
    var toggle = qs('.rc-toggle', group);
    if (toggle) toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
  }
  function addStream(group) {
    markDirty();
    var index = nextIndex('rows');
    var row = fromTemplate('rc-tpl-stream', { '__ROW__': index, '__ID__': uniqueId('stream'), '__GROUP__': group.getAttribute('data-group-id') });
    qs('tbody', group).appendChild(row);
    refreshInputSelects();
    setGroupOpen(group, true);
    updateGroup(group);
    field(row, 'name_').focus();
  }
  function addGroup() {
    markDirty();
    var index = nextIndex('group_rows');
    var group = fromTemplate('rc-tpl-group', { '__ROW__': index, '__GROUP__': uniqueId('group') });
    qs('#rc-groups').appendChild(group);
    addStream(group);
    field(group, 'group_name_').focus();
  }
  // Removing only marks an item; it is dropped on save and can be undone
  // until then. Disabled fields are not submitted, so save.cgi skips them.
  function setRemoved(el, removed) {
    el.classList.toggle('rc-deleted', removed);
    qsa('input, select, textarea', el).forEach(function(control) { control.disabled = removed; });
    qsa('button', el).forEach(function(button) {
      if (/rc-remove-|rc-undo/.test(button.className)) return;
      button.disabled = removed;
    });
    var buttons = qsa('.rc-remove-input, .rc-remove-stream, .rc-remove-group, .rc-undo', el).filter(function(button) {
      return button.closest('.rc-input-row, .rc-stream-row, .rc-group') === el;
    });
    buttons.forEach(function(button) {
      if (!button.getAttribute('data-remove-class')) button.setAttribute('data-remove-class', /rc-remove-\w+/.exec(button.className)[0]);
      var removeClass = button.getAttribute('data-remove-class');
      button.classList.toggle(removeClass, !removed);
      button.classList.toggle('rc-undo', removed);
      button.innerHTML = removed ? '<span aria-hidden="true">\u21a9\ufe0f</span> ' + t('undo') : '<span aria-hidden="true">\ud83d\uddd1\ufe0f</span> ' + t('remove');
      button.title = removed ? t('undo_title') : button.getAttribute('aria-label');
    });
    if (el.classList.contains('rc-group')) {
      qsa('.rc-stream-row', el).forEach(function(row) { row.classList.toggle('rc-deleted-parent', removed); });
      if (removed) setGroupOpen(el, false);
    }
    var group = el.closest('.rc-group');
    if (group) updateGroup(group);
    refreshInputSelects();
    markDirty();
  }
  function removeElement(el) { setRemoved(el, true); }
  function undoRemove(button) {
    var el = button.closest('.rc-input-row, .rc-stream-row, .rc-group');
    setRemoved(el, false);
    // Rows inside a group that was itself removed stay removed.
    qsa('.rc-stream-row.rc-deleted', el).forEach(function(row) {
      qsa('input, select', row).forEach(function(control) { control.disabled = true; });
    });
  }

  // Unsaved changes indicator and leave-page warning.
  var dirty = false;
  function markDirty() {
    if (dirty) return;
    dirty = true;
    root.classList.add('rc-dirty');
  }
  window.addEventListener('beforeunload', function(event) {
    if (!dirty || !document.body.contains(root)) return;
    event.preventDefault();
    event.returnValue = '';
  });
  // Client-side validation, mirroring the checks in save.cgi.
  var validated = false;
  function setError(input, message) {
    var holder = input.parentNode;
    var error = holder.querySelector('.rc-error');
    input.classList.toggle('rc-invalid', !!message);
    if (message) input.setAttribute('aria-invalid', 'true'); else input.removeAttribute('aria-invalid');
    if (!message) { if (error) error.parentNode.removeChild(error); return; }
    if (!error) {
      error = document.createElement('span');
      error.className = 'rc-error';
      error.setAttribute('role', 'alert');
      holder.appendChild(error);
    }
    error.textContent = message;
  }
  function validateInputs() {
    var errors = [];
    var ports = {};
    var count = 0;
    inputRows().forEach(function(row) {
      var host = field(row, 'input_host_'), port = field(row, 'input_port_');
      [host, port].forEach(function(el) { setError(el, ''); });
      if (row.classList.contains('rc-deleted')) return;
      if (!val(row, 'input_name_') && !host.value.trim() && !port.value.trim()) return;
      count++;
      if (!host.value.trim()) errors.push([host, t('err_host_required')]);
      else if (!/^[A-Za-z0-9_.-]+$/.test(host.value.trim())) errors.push([host, t('err_host_chars')]);
      var number = port.value.trim();
      if (!/^\d+$/.test(number) || Number(number) < 1 || Number(number) > 65535) errors.push([port, t('err_port_range')]);
      else if (ports[Number(number)]) errors.push([port, t('err_port_duplicate')]);
      else ports[Number(number)] = true;
    });
    if (!count && inputRows().length) errors.push([field(inputRows()[0], 'input_host_'), t('err_no_inputs')]);
    return errors;
  }
  function validateStreams() {
    var errors = [];
    qsa('.rc-stream-row').forEach(function(row) {
      var url = field(row, 'url_'), key = field(row, 'key_');
      setError(url, ''); setError(key, '');
      if (row.classList.contains('rc-deleted') || row.classList.contains('rc-deleted-parent') || !rowHasContent(row)) return;
      var value = url.value.trim();
      var match = /^rtmps?:\/\/([^\/:]+)(?::(\d+))?(\/.*)?$/i.exec(value);
      if (!value) errors.push([url, t('err_url_required')]);
      else if (!/^rtmps?:\/\//i.test(value)) errors.push([url, t('err_url_scheme')]);
      else if (/[\s;{}]/.test(value)) errors.push([url, t('err_unsafe')]);
      else if (!match) errors.push([url, t('err_url_host')]);
      else if (match[2] && (Number(match[2]) < 1 || Number(match[2]) > 65535)) errors.push([url, t('err_port_range')]);
      if (/[\s;{}]/.test(key.value.trim())) errors.push([key, t('err_unsafe')]);
    });
    return errors;
  }
  function validate() {
    var errors = validateInputs().concat(validateStreams());
    errors.forEach(function(error) { setError(error[0], error[1]); });
    return errors;
  }
  function revealField(input) {
    var panel = input.closest('.rc-tab-panel');
    if (panel) activateTab(panel.id.replace('rc-panel-', ''));
    var group = input.closest('.rc-group');
    if (group) setGroupOpen(group, true);
    if (input.type === 'password') toggleSecret(input.parentNode.querySelector('.rc-reveal'));
    input.focus();
  }

  var form = qs('#rc-form');
  if (form) form.addEventListener('submit', function(event) {
    var submitter = event.submitter;
    if (submitter && submitter.classList.contains('rc-service')) {
      // Start/Stop/Restart do not save the form.
      var question = submitter.getAttribute('data-confirm') || '';
      if (dirty) question = (question ? question + '\n\n' : '') + t('confirm_unsaved');
      if (question && !window.confirm(question)) { event.preventDefault(); return false; }
      dirty = false;
      return true;
    }
    validated = true;
    var errors = validate();
    var summary = qs('.rc-form-error');
    if (errors.length) {
      event.preventDefault();
      if (event.stopImmediatePropagation) event.stopImmediatePropagation();
      if (summary) summary.textContent = t('err_summary', { n: errors.length });
      revealField(errors[0][0]);
      return false;
    }
    if (summary) summary.textContent = '';
    dirty = false;
  }, true);

  function copyText(button) {
    var source = qs('.' + button.getAttribute('data-copy'), button.closest('tr'));
    var text = source ? source.textContent : '';
    function done(ok) {
      var original = button.getAttribute('data-label') || button.textContent;
      button.setAttribute('data-label', original);
      button.textContent = ok ? '\u2714' : '\u2716';
      button.title = ok ? t('copied') : t('copy_failed');
      setTimeout(function() { button.textContent = original; button.title = t('copy'); }, 1500);
    }
    function fallback() {
      var area = document.createElement('textarea');
      area.value = text;
      area.setAttribute('readonly', '');
      area.style.position = 'fixed';
      area.style.opacity = '0';
      document.body.appendChild(area);
      area.select();
      var ok = false;
      try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
      document.body.removeChild(area);
      done(ok);
    }
    if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(text).then(function() { done(true); }, fallback);
    else fallback();
  }

  function toggleSecret(button) {
    var input = button.parentNode.querySelector('input');
    var show = input.type === 'password';
    input.type = show ? 'text' : 'password';
    button.setAttribute('aria-pressed', show ? 'true' : 'false');
    var label = show ? t('hide_key') : t('show_key');
    button.title = label;
    button.setAttribute('aria-label', label);
  }

  root.addEventListener('click', function(event) {
    var title = event.target.closest('.rc-group-title');
    if (title) { var titleGroup = title.closest('.rc-group'); setGroupOpen(titleGroup, !titleGroup.classList.contains('rc-open')); return; }
    var target = event.target.closest('button');
    if (!target || !root.contains(target)) return;
    var group = target.closest('.rc-group');
    if (target.classList.contains('rc-tab')) activateTab(target.getAttribute('data-tab'));
    else if (target.classList.contains('rc-add-input')) addInput();
    else if (target.classList.contains('rc-add-group')) addGroup();
    else if (target.classList.contains('rc-add-stream')) addStream(group);
    else if (target.classList.contains('rc-toggle')) setGroupOpen(group, !group.classList.contains('rc-open'));
    else if (target.classList.contains('rc-edit-group')) { setGroupOpen(group, true); field(group, 'group_name_').focus(); }
    else if (target.classList.contains('rc-reveal')) toggleSecret(target);
    else if (target.classList.contains('rc-copy')) copyText(target);
    else if (target.classList.contains('rc-undo')) undoRemove(target);
    else if (target.classList.contains('rc-remove-stream')) removeElement(target.closest('.rc-stream-row'));
    else if (target.classList.contains('rc-remove-group')) removeElement(group);
    else if (target.classList.contains('rc-remove-input')) removeElement(target.closest('.rc-input-row'));
    else return;
    event.preventDefault();
  });
  // Platform presets fill the stream URL; editing the URL re-detects the preset.
  function normalizeUrl(url) { return String(url || '').trim().replace(/\/+$/, '').toLowerCase(); }
  function applyPreset(select) {
    var row = select.closest('.rc-stream-row');
    var option = select.options[select.selectedIndex];
    var url = option.getAttribute('data-url');
    if (!url) return;
    field(row, 'url_').value = url;
    updateProtocol(row);
    var name = field(row, 'name_');
    if (!name.value.trim()) name.value = option.textContent;
    var key = field(row, 'key_');
    if (key && !key.value) key.focus();
  }
  function updateProtocol(row) {
    var label = qs('.rc-protocol', row);
    var match = /^(rtmps?):\/\//i.exec(val(row, 'url_'));
    if (label) label.textContent = match ? match[1].toUpperCase() : '\u2014';
  }
  function detectPreset(row) {
    updateProtocol(row);
    var select = qs('.rc-preset', row);
    if (!select) return;
    var url = normalizeUrl(val(row, 'url_'));
    var match = '';
    Array.prototype.forEach.call(select.options, function(option) {
      if (option.value && normalizeUrl(option.getAttribute('data-url')) === url) match = option.value;
    });
    select.value = match;
  }

  root.addEventListener('keydown', function(event) {
    var title = event.target.closest && event.target.closest('.rc-group-title');
    if (title && (event.key === 'Enter' || event.key === ' ')) { event.preventDefault(); title.click(); }
  });

  root.addEventListener('focusout', function(event) {
    // Moving straight to a save button validates on submit instead; showing
    // errors here would shift the layout and make the click miss the button.
    if (event.relatedTarget && event.relatedTarget.type === 'submit') return;
    if (event.target.matches && event.target.matches('[name^="input_host_"], [name^="input_port_"], [name^="url_"], [name^="key_"]')) {
      var errors = validated ? validate() : (event.target.name.indexOf('input_') === 0 ? validateInputs() : validateStreams());
      if (!validated) errors.forEach(function(error) { if (error[0] === event.target) setError(error[0], error[1]); });
    }
  });

  root.addEventListener('input', function(event) {
    if (validated) validate();
    if (event.target.name !== 'tab') markDirty();
    if (event.target.name && event.target.name.indexOf('url_') === 0) detectPreset(event.target.closest('.rc-stream-row'));
    var inputRow = event.target.closest('.rc-input-row');
    if (inputRow) { updateEndpoint(inputRow); refreshInputSelects(); }
    var group = event.target.closest('.rc-group');
    if (group) updateGroup(group);
  });
  root.addEventListener('change', function(event) {
    markDirty();
    if (event.target.classList.contains('rc-preset')) applyPreset(event.target);
    var group = event.target.closest('.rc-group');
    if (group) updateGroup(group);
  });

  // Live statistics (Monitoring tab), refreshed every 5 seconds while visible.
  var live = qs('#rc-live');
  function el(tag, cls, text) { var node = document.createElement(tag); if (cls) node.className = cls; if (text !== undefined) node.textContent = text; return node; }
  function pill(kind, text) { return el('span', 'rc-status rc-st-' + kind, text); }
  function formatBitrate(bits) { return bits >= 1e6 ? (bits / 1e6).toFixed(1) + ' Mbps' : Math.round(bits / 1e3) + ' kbps'; }
  function formatDuration(ms) {
    var total = Math.floor(ms / 1000), h = Math.floor(total / 3600), m = Math.floor(total % 3600 / 60), sec = total % 60;
    return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(sec).padStart(2, '0');
  }
  function renderLive(status) {
    live.innerHTML = '';
    if (!status.running) { live.appendChild(el('p', 'rc-hint', t('live_not_running'))); return; }
    if (!status.available) { live.appendChild(el('p', 'rc-hint', t('live_unavailable', { error: status.error ? ' (' + status.error + ')' : '' }))); return; }
    status.inputs.forEach(function(input) {
      var card = el('div', 'rc-live-card');
      var head = el('div', 'rc-live-head');
      head.appendChild(el('b', '', (input.name || input.id) + ' (' + input.port + ')'));
      var publishing = input.streams.filter(function(stream) { return stream.publishing; });
      head.appendChild(publishing.length ? pill('live', t('live_receiving')) : pill('off', t('live_no_signal')));
      head.appendChild(el('span', 'rc-hint', t('live_pushes', { n: input.pushes })));
      card.appendChild(head);
      publishing.forEach(function(stream) {
        var facts = [t('live_stream_name', { name: stream.name }), formatBitrate(stream.bw_in), t('live_uptime', { time: formatDuration(stream.time_ms) })];
        if (stream.width) facts.push(stream.width + '×' + stream.height + (stream.fps ? ' @ ' + stream.fps + ' fps' : ''));
        if (stream.video_codec || stream.audio_codec) facts.push([stream.video_codec, stream.audio_codec].filter(Boolean).join(' / '));
        card.appendChild(el('div', 'rc-live-facts', facts.join(' · ')));
      });
      live.appendChild(card);
    });
    live.appendChild(el('p', 'rc-hint', t('live_updated', { time: new Date().toLocaleTimeString() })));
  }
  function pollLive() {
    if (!live || !document.body.contains(root)) return;
    var panel = qs('#rc-panel-monitoring');
    if (panel && panel.classList.contains('rc-active') && !document.hidden) {
      fetch(live.getAttribute('data-url'), { credentials: 'same-origin', cache: 'no-store' })
        .then(function(response) { if (!response.ok) throw new Error(response.status); return response.json(); })
        .then(renderLive)
        .catch(function() { live.innerHTML = ''; live.appendChild(el('p', 'rc-hint', t('live_unavailable', { error: '' }))); });
    }
    setTimeout(pollLive, 5000);
  }
  if (live) {
    pollLive();
    qsa('.rc-tab').forEach(function(tab) {
      tab.addEventListener('click', function() { if (tab.getAttribute('data-tab') === 'monitoring') setTimeout(function() { if (live) fetchOnce(); }, 0); });
    });
  }
  function fetchOnce() {
    fetch(live.getAttribute('data-url'), { credentials: 'same-origin', cache: 'no-store' })
      .then(function(response) { return response.json(); }).then(renderLive).catch(function() {});
  }

  qsa('.rc-group').forEach(function(group) { updateGroup(group); });
  if (qsa('.rc-group').length === 1) setGroupOpen(qs('.rc-group'), true);
})();
