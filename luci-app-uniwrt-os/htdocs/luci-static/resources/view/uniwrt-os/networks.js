'use strict';
'require view';
'require rpc';
'require ui';
'require uqr';
'require uniwrt_os_wifiqr';

var callGetState = rpc.declare({
	object: 'uniwrt_os',
	method: 'get_state',
	expect: { '': {} }
});

var callPreviewNetwork = rpc.declare({
	object: 'uniwrt_os',
	method: 'preview_network',
	params: [ 'mode', 'id', 'name', 'vlan_id', 'subnet', 'preset', 'dhcp_enabled', 'dhcp_start', 'dhcp_limit', 'port_modes', 'wifi', 'policy' ],
	expect: { '': {} }
});

var callSaveNetwork = rpc.declare({
	object: 'uniwrt_os',
	method: 'save_network',
	params: [ 'mode', 'id', 'name', 'vlan_id', 'subnet', 'preset', 'dhcp_enabled', 'dhcp_start', 'dhcp_limit', 'port_modes', 'wifi', 'policy' ],
	expect: { '': {} }
});

var callDeleteNetwork = rpc.declare({
	object: 'uniwrt_os',
	method: 'delete_network',
	params: [ 'id' ],
	expect: { '': {} }
});

var callConfirmApply = rpc.declare({
	object: 'uniwrt_os',
	method: 'confirm_apply',
	params: [ 'token' ],
	expect: { '': {} }
});

var callRollbackApply = rpc.declare({
	object: 'uniwrt_os',
	method: 'rollback_apply',
	expect: { '': {} }
});

var PRESETS = [
	{
		id: 'trusted',
		title: _('Trusted'),
		badge: 'ok',
		desc: _('Full LAN + Internet access, router SSH/LuCI allowed.')
	},
	{
		id: 'iot',
		title: _('IoT'),
		badge: 'warn',
		desc: _('Internet + one-way LAN to IoT allowed; IoT cannot reach LAN or router.')
	},
	{
		id: 'guest',
		title: _('Guest'),
		badge: 'accent',
		desc: _('Internet only; blocked from LAN & router. Enables Wi-Fi client isolation.')
	},
	{
		id: 'isolated',
		title: _('Isolated / Lab'),
		badge: 'crit',
		desc: _('Local VLAN only; no Internet and no LAN access.')
	},
	{
		id: 'custom',
		title: _('Custom'),
		badge: '',
		desc: _('Choose exactly which networks and router services are reachable.')
	}
];

function presetInfo(id) {
	for (var i = 0; i < PRESETS.length; i++)
		if (PRESETS[i].id === id) return PRESETS[i];
	if (id === 'wan') return { id: 'wan', title: _('WAN / Uplink'), badge: '', desc: _('Upstream internet connection') };
	return { id: id || 'custom', title: id || _('Custom'), badge: '', desc: '' };
}

function nextFreeVlan(networks) {
	var used = {};
	networks.forEach(function(n) { if (n.vlan_id) used[n.vlan_id] = true; });
	for (var v = 20; v <= 4000; v += 10)
		if (!used[v]) return v;
	for (var k = 10; k <= 4000; k++)
		if (!used[k]) return k;
	return 100;
}

function suggestSubnet(vid) {
	var third = (vid >= 2 && vid <= 254) ? vid : ((vid % 200) + 50);
	return '192.168.' + third + '.1/24';
}

function presetPolicy(preset, networkId) {
	return {
		internet: preset !== 'isolated',
		router_access: preset === 'trusted' ? 'all' : 'dhcp_dns',
		allow_to: preset === 'trusted' && networkId !== 'lan' ? [ 'lan' ] : [],
		allow_from: (preset === 'trusted' || preset === 'iot') && networkId !== 'lan' ? [ 'lan' ] : []
	};
}

function loadStylesheet() {
	var href = '/luci-static/uniwrt-os/style.css?v=0.2.0';
	if (!document.querySelector('link[data-uos="1"]')) {
		document.head.appendChild(E('link', {
			'rel': 'stylesheet',
			'href': href,
			'data-uos': '1'
		}));
	}
}

return view.extend({
	state: null,
	pendingToken: null,
	countdownTimer: null,
	countdownLeft: 0,

	load: function() {
		loadStylesheet();
		return callGetState();
	},

	refreshState: function() {
		var self = this;
		return callGetState().then(function(st) {
			self.state = st;
			self.renderBody();
		});
	},

	startConfirmTimer: function(token, seconds, autoConfirm) {
		var self = this;
		this.pendingToken = token;
		this.countdownLeft = seconds || 60;
		if (this.countdownTimer) clearInterval(this.countdownTimer);

		if (!autoConfirm) {
			/* Safe edits that don't alter management LAN confirm once RPC succeeds after reload */
			setTimeout(function() {
				callConfirmApply(token).then(function() {
					self.pendingToken = null;
					if (self.countdownTimer) clearInterval(self.countdownTimer);
					self.refreshState();
				}).catch(function() {
					/* Wait for user / timer if reload delayed */
				});
			}, 2500);
		}

		this.countdownTimer = setInterval(function() {
			self.countdownLeft--;
			var el = document.getElementById('uos-countdown');
			if (el) el.textContent = self.countdownLeft + 's';
			if (self.countdownLeft <= 0) {
				clearInterval(self.countdownTimer);
				self.pendingToken = null;
				self.refreshState();
			}
		}, 1000);
		this.renderBody();
	},

	openNetworkModal: function(existingNet) {
		var self = this;
		var st = this.state;
		var isEdit = !!existingNet;
		var isLan = isEdit && existingNet.id === 'lan';

		var defVid = isEdit ? (existingNet.vlan_id || 1) : nextFreeVlan(st.networks);
		var initial = {
			mode: isEdit ? 'edit' : 'create',
			id: isEdit ? existingNet.id : '',
			name: isEdit ? existingNet.name : '',
			vlan_id: defVid,
			subnet: isEdit ? existingNet.subnet : suggestSubnet(defVid),
			preset: isEdit ? (existingNet.preset || 'iot') : 'iot',
			dhcp_enabled: isEdit ? existingNet.dhcp_enabled : true,
			dhcp_start: isEdit ? (existingNet.dhcp.start || '100') : '100',
			dhcp_limit: isEdit ? (existingNet.dhcp.limit || '150') : '150',
			port_modes: {},
			wifi: {
				enabled: false,
				section: '',
				device: (st.radios && st.radios[0]) ? st.radios[0].name : 'radio0',
				ssid: '',
				key: '',
				encryption: 'none',
				isolate: false,
				hidden: false
			}
		};

		(st.topology.ports || []).forEach(function(p) {
			initial.port_modes[String(p.num)] = (isEdit && existingNet.port_modes && existingNet.port_modes[String(p.num)]) || 'off';
		});

		if (isEdit && existingNet.ssids && existingNet.ssids.length) {
			var w0 = existingNet.ssids[0];
			initial.wifi = {
				enabled: !w0.disabled,
				section: w0.section,
				device: w0.device,
				ssid: w0.ssid,
				key: '',
				encryption: w0.encryption || 'none',
				isolate: !!w0.isolate,
				hidden: !!w0.hidden
			};
		}

		var nameInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': initial.name, 'placeholder': 'e.g. IoT, Guest, Cameras' });
		var vlanInput = E('input', { 'type': 'number', 'class': 'cbi-input-text', 'min': '2', 'max': '4094', 'value': String(initial.vlan_id), 'disabled': isLan ? '' : null });
		var subnetInput = E('input', { 'type': 'text', 'class': 'cbi-input-text uos-mono', 'value': initial.subnet, 'placeholder': '192.168.20.1/24' });
		var subnetTouched = isEdit;

		vlanInput.addEventListener('input', function() {
			if (!isEdit && !subnetTouched) {
				var v = parseInt(vlanInput.value, 10);
				if (v >= 2 && v <= 4094) subnetInput.value = suggestSubnet(v);
			}
		});
		subnetInput.addEventListener('input', function() { subnetTouched = true; });

		var dhcpCheck = E('input', { 'type': 'checkbox', 'checked': initial.dhcp_enabled ? '' : null });
		var dhcpStartInput = E('input', { 'type': 'number', 'class': 'cbi-input-text', 'value': initial.dhcp_start, 'min': '2', 'max': '250' });
		var dhcpLimitInput = E('input', { 'type': 'number', 'class': 'cbi-input-text', 'value': initial.dhcp_limit, 'min': '1', 'max': '250' });

		var wifiCheck = E('input', { 'type': 'checkbox', 'checked': initial.wifi.enabled ? '' : null });
		var ssidInput = E('input', { 'type': 'text', 'class': 'cbi-input-text', 'value': initial.wifi.ssid, 'placeholder': 'e.g. Home-IoT' });
		var pskInput = E('input', { 'type': 'password', 'class': 'cbi-input-text', 'value': '', 'placeholder': isEdit && initial.wifi.section ? _('Leave blank to keep current security; enter 8+ chars to change') : _('8–63 chars (leave blank for open)') });
		var pskShowCheck = E('input', { 'type': 'checkbox' });
		var pskCopyButton = E('button', { 'type': 'button', 'class': 'cbi-button', 'disabled': true }, [ _('Copy entered passphrase') ]);
		var wifiQrButton = E('button', { 'type': 'button', 'class': 'cbi-button', 'disabled': true }, [ _('Show Wi-Fi QR code') ]);
		var wifiQrHint = E('small', {});
		var wifiQrPreview = E('div', { 'style': 'display:none' });
		var isoCheck = E('input', { 'type': 'checkbox', 'checked': initial.wifi.isolate ? '' : null });
		var hiddenCheck = E('input', { 'type': 'checkbox', 'checked': initial.wifi.hidden ? '' : null });

		function hideWifiQrPreview() {
			wifiQrPreview.innerHTML = '';
			wifiQrPreview.style.display = 'none';
			wifiQrButton.textContent = _('Show Wi-Fi QR code');
		}

		function updateWifiQrButton() {
			var needsNewKey = initial.wifi.section && initial.wifi.encryption != 'none';
			var keyLength = pskInput.value.length;
			var invalidKey = keyLength > 0 && (keyLength < 8 || keyLength > 63);
			wifiQrButton.disabled = !ssidInput.value.trim() || invalidKey || (needsNewKey && !pskInput.value);
			wifiQrHint.textContent = invalidKey
				? _('Wi-Fi passphrases must be 8–63 characters to generate a QR code.')
				: (needsNewKey && !pskInput.value
					? _('Enter the passphrase to generate a QR code; saved keys are not exposed.')
					: _('The QR code contains the SSID and any entered passphrase.'));
		}

		pskInput.addEventListener('input', function() {
			pskCopyButton.disabled = !pskInput.value;
			hideWifiQrPreview();
			updateWifiQrButton();
		});
		pskShowCheck.addEventListener('change', function() {
			pskInput.type = pskShowCheck.checked ? 'text' : 'password';
		});
		pskCopyButton.addEventListener('click', function() {
			if (!pskInput.value)
				return;

			if (!navigator.clipboard || !navigator.clipboard.writeText) {
				ui.addNotification(null, E('p', {}, [ _('Clipboard access is unavailable; copy the passphrase manually.') ]), 'error');
				return;
			}

			navigator.clipboard.writeText(pskInput.value).then(function() {
				ui.addNotification(null, E('p', {}, [ _('Entered passphrase copied to clipboard.') ]), 'info');
			}).catch(function() {
				ui.addNotification(null, E('p', {}, [ _('Could not copy the entered passphrase; copy it manually.') ]), 'error');
			});
		});
		wifiQrButton.addEventListener('click', function() {
			if (wifiQrButton.disabled)
				return;

			if (wifiQrPreview.style.display != 'none') {
				hideWifiQrPreview();
				return;
			}

			var svg;

			try {
				var payload = uniwrt_os_wifiqr.createPayload(
					ssidInput.value.trim(), pskInput.value, !!hiddenCheck.checked
				);
				svg = E(uqr.renderSVG(payload, { pixelSize: 4, ecc: 'M' }));
			}
			catch (err) {
				ui.addNotification(null, E('p', {}, [
					_('Could not generate the Wi-Fi QR code: %s').format(err.message || String(err))
				]), 'error');
				return;
			}

			svg.style.width = 'min(100%, 320px)';
			svg.style.height = 'auto';
			wifiQrPreview.appendChild(E('p', {}, [
				_('This code contains the SSID and any entered passphrase. Share it only with trusted people.')
			]));
			wifiQrPreview.appendChild(E('div', { 'style': 'display:flex;justify-content:center;overflow:auto' }, [ svg ]));
			wifiQrPreview.style.display = '';
			wifiQrButton.textContent = _('Hide Wi-Fi QR code');
		});

		nameInput.addEventListener('input', function() {
			if (!isEdit && !ssidInput.dataset.touched && nameInput.value.trim()) {
				ssidInput.value = nameInput.value.trim();
				hideWifiQrPreview();
				updateWifiQrButton();
			}
		});
		ssidInput.addEventListener('input', function() {
			ssidInput.dataset.touched = '1';
			hideWifiQrPreview();
			updateWifiQrButton();
		});
		hiddenCheck.addEventListener('change', hideWifiQrPreview);
		updateWifiQrButton();

		var selectedPreset = initial.preset;
		var defaultPolicy = presetPolicy(initial.preset, initial.id);
		var currentPolicy = isEdit && existingNet.policy ? existingNet.policy : defaultPolicy;
		var internetCheck = E('input', {
			'type': 'checkbox',
			'checked': currentPolicy.internet ? '' : null
		});
		var routerAccessSelect = E('select', { 'class': 'cbi-input-select' }, [
			E('option', { 'value': 'all' }, [ _('All router services') ]),
			E('option', { 'value': 'management' }, [ _('Management + DHCP/DNS') ]),
			E('option', { 'value': 'dhcp_dns' }, [ _('DHCP/DNS only') ]),
			E('option', { 'value': 'none' }, [ _('No router services') ])
		]);
		routerAccessSelect.value = currentPolicy.router_access || defaultPolicy.router_access;

		var policyRows = [];
		var policyMatrix = E('div', { 'class': 'uos-access-matrix' });
		(st.networks || []).filter(function(n) {
			return n.role !== 'wan' && n.id !== initial.id && n.zone;
		}).forEach(function(net) {
			var allowTo = E('input', {
				'type': 'checkbox',
				'checked': currentPolicy.allow_to && currentPolicy.allow_to.indexOf(net.id) !== -1 ? '' : null
			});
			var allowFrom = E('input', {
				'type': 'checkbox',
				'checked': currentPolicy.allow_from && currentPolicy.allow_from.indexOf(net.id) !== -1 ? '' : null
			});
			policyRows.push({ id: net.id, allowTo: allowTo, allowFrom: allowFrom });
			policyMatrix.appendChild(E('div', { 'class': 'uos-access-row' }, [
				E('div', { 'class': 'uos-access-network' }, [
					E('strong', {}, [ net.name ]),
					E('small', {}, [ net.id + (net.vlan_id ? ' · VLAN ' + net.vlan_id : '') ])
				]),
				E('label', { 'class': 'uos-access-toggle' }, [ allowTo, _('Allow') ]),
				E('label', { 'class': 'uos-access-toggle' }, [ allowFrom, _('Allow') ])
			]));
		});

		var presetContainer = E('div', { 'class': 'uos-presets' });
		function updatePresetSelection() {
			Array.prototype.forEach.call(presetContainer.children, function(button) {
				button.classList.toggle('active', button.dataset.preset === selectedPreset);
			});
		}
		function selectCustomPreset() {
			selectedPreset = 'custom';
			updatePresetSelection();
		}
		function setPolicyForPreset(preset) {
			if (preset === 'custom') {
				selectCustomPreset();
				return;
			}

			var policy = presetPolicy(preset, initial.id);
			selectedPreset = preset;
			internetCheck.checked = policy.internet;
			routerAccessSelect.value = policy.router_access;
			policyRows.forEach(function(row) {
				row.allowTo.checked = policy.allow_to.indexOf(row.id) !== -1;
				row.allowFrom.checked = policy.allow_from.indexOf(row.id) !== -1;
			});
			isoCheck.checked = preset === 'guest';
			updatePresetSelection();
		}
		if (!isLan) {
			PRESETS.forEach(function(p) {
				var btn = E('button', {
					'type': 'button',
					'class': 'uos-preset',
					'data-preset': p.id
				}, [
					E('div', { 'class': 'uos-preset-title' }, [ p.title ]),
					E('div', { 'class': 'uos-preset-desc' }, [ p.desc ])
				]);
				btn.addEventListener('click', function() { setPolicyForPreset(p.id); });
				presetContainer.appendChild(btn);
			});
			updatePresetSelection();
		}
		[internetCheck, routerAccessSelect].forEach(function(control) {
			control.addEventListener('change', selectCustomPreset);
		});
		policyRows.forEach(function(row) {
			row.allowTo.addEventListener('change', selectCustomPreset);
			row.allowFrom.addEventListener('change', selectCustomPreset);
		});

		function collectPolicy() {
			return {
				internet: !!internetCheck.checked,
				router_access: routerAccessSelect.value,
				allow_to: policyRows.filter(function(row) { return row.allowTo.checked; }).map(function(row) { return row.id; }),
				allow_from: policyRows.filter(function(row) { return row.allowFrom.checked; }).map(function(row) { return row.id; })
			};
		}

		var portState = Object.assign({}, initial.port_modes);
		var portsContainer = E('div', { 'class': 'uos-port-matrix' });
		(st.topology.ports || []).forEach(function(port) {
			var pKey = String(port.num);
			var seg = E('div', { 'class': 'uos-seg' });
			var modes = [
				{ id: 'off', label: _('Off') },
				{ id: 'tagged', label: _('Tagged (Trunk)') },
				{ id: 'untagged', label: _('Untagged (Access)') }
			];
			modes.forEach(function(m) {
				var b = E('button', {
					'type': 'button',
					'class': (portState[pKey] === m.id) ? 'active' : ''
				}, [ m.label ]);
				b.addEventListener('click', function() {
					portState[pKey] = m.id;
					Array.prototype.forEach.call(seg.children, function(x) { x.classList.remove('active'); });
					b.classList.add('active');
				});
				seg.appendChild(b);
			});

			portsContainer.appendChild(E('div', { 'class': 'uos-port-row' }, [
				E('div', {}, [
					E('strong', {}, [ port.label ]),
					' ',
					E('span', { 'class': 'uos-pill ' + (port.up ? 'ok' : '') }, [
						port.up ? (port.speed || _('Link Up')) : _('Unplugged')
					])
				]),
				seg
			]));
		});

		var feedbackBox = E('div', {});
		var previewBox = E('div', {});

		function collectPayload() {
			return {
				mode: initial.mode,
				id: initial.id,
				name: nameInput.value.trim(),
				vlan_id: parseInt(vlanInput.value, 10) || 0,
				subnet: subnetInput.value.trim(),
				preset: isLan ? 'trusted' : selectedPreset,
				policy: collectPolicy(),
				dhcp_enabled: !!dhcpCheck.checked,
				dhcp_start: dhcpStartInput.value.trim(),
				dhcp_limit: dhcpLimitInput.value.trim(),
				port_modes: portState,
				wifi: {
					enabled: !!wifiCheck.checked,
					section: initial.wifi.section || undefined,
					device: initial.wifi.device,
					ssid: ssidInput.value.trim(),
					key: pskInput.value,
					isolate: !!isoCheck.checked,
					hidden: !!hiddenCheck.checked
				}
			};
		}

		function showFeedback(res) {
			feedbackBox.innerHTML = '';
			if (res.errors && res.errors.length) {
				res.errors.forEach(function(e) {
					feedbackBox.appendChild(E('div', { 'class': 'uos-msg err', 'style': 'margin-bottom:6px' }, [ e ]));
				});
			}
			if (res.warnings && res.warnings.length) {
				res.warnings.forEach(function(w) {
					feedbackBox.appendChild(E('div', { 'class': 'uos-msg warn', 'style': 'margin-bottom:6px' }, [ w ]));
				});
			}
		}

		var previewBtn = E('button', { 'type': 'button', 'class': 'cbi-button' }, [ _('Preview OpenWrt Changes') ]);
		previewBtn.addEventListener('click', function() {
			var p = collectPayload();
			callPreviewNetwork(
				p.mode, p.id, p.name, p.vlan_id, p.subnet, p.preset,
				p.dhcp_enabled, p.dhcp_start, p.dhcp_limit, p.port_modes, p.wifi, p.policy
			).then(function(res) {
				showFeedback(res);
				previewBox.innerHTML = '';
				if (res.uci_commands && res.uci_commands.length) {
					previewBox.appendChild(E('div', { 'style': 'margin-top:8px' }, [
						E('div', { 'style': 'font-size:0.8rem;font-weight:600;margin-bottom:4px' }, [
							_('Generated OpenWrt UCI Plan (what this replaces manually):')
						]),
						E('pre', { 'class': 'uos-code' }, [ res.uci_commands.join('\n') ])
					]));
				}
			});
		});

		var saveBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-apply' }, [
			isEdit ? _('Save & Apply') : _('Create & Apply')
		]);
		saveBtn.addEventListener('click', function() {
			saveBtn.disabled = true;
			var p = collectPayload();
			callSaveNetwork(
				p.mode, p.id, p.name, p.vlan_id, p.subnet, p.preset,
				p.dhcp_enabled, p.dhcp_start, p.dhcp_limit, p.port_modes, p.wifi, p.policy
			).then(function(res) {
				saveBtn.disabled = false;
				if (!res.ok) {
					showFeedback(res);
					return;
				}
				ui.hideModal();
				self.startConfirmTimer(res.token, res.rollback_seconds, !!res.management_affected);
			}).catch(function(err) {
				saveBtn.disabled = false;
				feedbackBox.innerHTML = '';
				feedbackBox.appendChild(E('div', { 'class': 'uos-msg err' }, [ String(err) ]));
			});
		});

		var cancelBtn = E('button', { 'type': 'button', 'class': 'cbi-button' }, [ _('Cancel') ]);
		cancelBtn.addEventListener('click', ui.hideModal);

		var wifiBox = E('div', { 'class': 'uos-form-grid', 'style': initial.wifi.enabled ? '' : 'display:none' }, [
			E('div', { 'class': 'uos-field' }, [
				E('label', {}, [ _('Wi-Fi SSID') ]),
				ssidInput
			]),
			E('div', { 'class': 'uos-field' }, [
				E('label', {}, [ _('Passphrase (WPA2)') ]),
				pskInput,
				E('label', { 'style': 'display:flex;align-items:center;gap:8px;cursor:pointer' }, [
					pskShowCheck, _('Show entered passphrase')
				]),
				pskCopyButton,
				wifiQrButton,
				wifiQrHint,
				wifiQrPreview
			]),
			E('div', { 'class': 'uos-field', 'style': 'justify-content:center' }, [
				E('label', { 'style': 'display:flex;align-items:center;gap:8px;cursor:pointer' }, [
					isoCheck, _('Isolate Wi-Fi clients from each other')
				])
			]),
			E('div', { 'class': 'uos-field', 'style': 'justify-content:center' }, [
				E('label', { 'style': 'display:flex;align-items:center;gap:8px;cursor:pointer' }, [
					hiddenCheck, _('Hide SSID from scan lists')
				]),
				E('small', {}, [
					_('This hides the network name from normal scans; it is not a security feature.')
				])
			])
		]);
		wifiCheck.addEventListener('change', function() {
			wifiBox.style.display = wifiCheck.checked ? '' : 'none';
		});

		var dhcpBox = E('div', { 'class': 'uos-form-grid', 'style': initial.dhcp_enabled ? '' : 'display:none' }, [
			E('div', { 'class': 'uos-field' }, [
				E('label', {}, [ _('DHCP Pool Start Offset') ]),
				dhcpStartInput
			]),
			E('div', { 'class': 'uos-field' }, [
				E('label', {}, [ _('DHCP Pool Size (Limit)') ]),
				dhcpLimitInput
			])
		]);
		dhcpCheck.addEventListener('change', function() {
			dhcpBox.style.display = dhcpCheck.checked ? '' : 'none';
		});

		var body = E('div', { 'class': 'uos-form' }, [
			feedbackBox,
			E('div', { 'class': 'uos-form-grid' }, [
				E('div', { 'class': 'uos-field' }, [
					E('label', {}, [ _('Network Name') ]),
					nameInput
				]),
				E('div', { 'class': 'uos-field' }, [
					E('label', {}, [ _('VLAN ID (802.1Q)') ]),
					vlanInput,
					E('small', {}, [ isLan ? _('Default LAN stays on VLAN 1') : _('2–4094 (auto-creates eth0.<id>)') ])
				]),
				E('div', { 'class': 'uos-field' }, [
					E('label', {}, [ _('Gateway IP / Subnet') ]),
					subnetInput,
					E('small', {}, [ _('Router IP + mask, e.g. 192.168.20.1/24') ])
				])
			]),

			isLan ? E('div', {}) : E('div', { 'class': 'uos-field' }, [
				E('label', {}, [ _('Isolation & Security Preset') ]),
				presetContainer,
				E('small', {}, [ _('Presets are starting points. Adjust individual access below at any time.') ])
			]),

			E('section', { 'class': 'uos-policy-panel' }, [
				E('div', { 'class': 'uos-policy-heading' }, [
					E('div', {}, [
						E('h3', {}, [ _('Traffic & Router Access') ]),
						E('p', {}, [ _('Choose which networks this network can reach, which networks can reach it, and which router services it may use.') ])
					]),
					E('label', { 'class': 'uos-internet-toggle' }, [
						internetCheck,
						E('span', {}, [
							E('strong', {}, [ _('Internet access') ]),
							E('small', {}, [ _('Allow this network to reach the WAN.') ])
						])
					])
				]),
				E('div', { 'class': 'uos-form-grid uos-policy-router' }, [
					E('div', { 'class': 'uos-field' }, [
						E('label', {}, [ _('Access to the router') ]),
						routerAccessSelect,
						E('small', {}, [ _('Management includes LuCI and SSH. DHCP and DNS are allowed for the selected modes unless router access is disabled.') ])
					])
				]),
				E('div', { 'class': 'uos-access-table' }, [
					E('div', { 'class': 'uos-access-row uos-access-header' }, [
						E('strong', {}, [ _('Network') ]),
						E('strong', {}, [ _('This network can reach') ]),
						E('strong', {}, [ _('Can reach this network') ])
					]),
					policyMatrix
				]),
				(st.networks || []).filter(function(n) {
					return n.role !== 'wan' && n.id !== initial.id && n.zone;
				}).length ? E('div', { 'class': 'uos-help-box' }, [
					_('Each direction is controlled separately. Replies to connections are allowed automatically. Only listed local networks are managed here; VPN and other firewall zones are left unchanged.')
				]) : E('div', { 'class': 'uos-help-box' }, [
					_('Create another local network to configure network-to-network access here. VPN and other firewall zones are left unchanged.')
				]),
				isLan ? E('div', { 'class': 'uos-msg warn' }, [
					_('Changing router access on Default LAN can disconnect this session. Keep a working management path; risky changes require explicit confirmation.')
				]) : E('div', {})
			]),

			E('div', { 'class': 'uos-field' }, [
				E('label', { 'style': 'display:flex;align-items:center;gap:8px;cursor:pointer' }, [
					dhcpCheck, _('Enable DHCP Server on this network')
				]),
				dhcpBox
			]),

			E('div', { 'class': 'uos-field' }, [
				E('label', {}, [ _('Physical Switch Ports (' + (st.topology.switch_name || 'switch') + ')') ]),
				portsContainer,
				E('div', { 'class': 'uos-help-box' }, [
					E('strong', {}, [ _('Port modes: ') ]),
					_('Off = Wi-Fi only (or not on wired ports) · Tagged = carries this VLAN alongside LAN to a managed switch/AP · Untagged = dedicates this port directly to this VLAN.')
				])
			]),

			(st.radios && st.radios.length) ? E('div', { 'class': 'uos-field' }, [
				E('label', { 'style': 'display:flex;align-items:center;gap:8px;cursor:pointer' }, [
					wifiCheck, _('Attach a Wi-Fi SSID to this network (' + st.radios[0].name + ')')
				]),
				wifiBox
			]) : E('div', {}),

			previewBox,

			E('div', { 'style': 'display:flex;justify-content:space-between;align-items:center;gap:8px;flex-wrap:wrap;padding-top:6px;border-top:1px solid var(--u-line, #e3e6e9)' }, [
				previewBtn,
				E('div', { 'style': 'display:flex;gap:8px' }, [ cancelBtn, saveBtn ])
			])
		]);

		ui.showModal(isEdit ? _('Edit Network: ') + existingNet.name : _('Create Network & VLAN'), [ body ]);
	},

	openInspectModal: function(net) {
		var st = this.state;
		var payload = {
			mode: 'edit',
			id: net.id,
			name: net.name,
			vlan_id: net.vlan_id || 1,
			subnet: net.subnet || '192.168.1.1/24',
			preset: net.preset || 'trusted',
			dhcp_enabled: net.dhcp_enabled,
			dhcp_start: net.dhcp.start || '100',
			dhcp_limit: net.dhcp.limit || '150',
			port_modes: net.port_modes || {},
			policy: net.policy || presetPolicy(net.preset || 'trusted', net.id),
			wifi: { enabled: false }
		};

		callPreviewNetwork(
			payload.mode, payload.id, payload.name, payload.vlan_id, payload.subnet,
			payload.preset, payload.dhcp_enabled, payload.dhcp_start, payload.dhcp_limit,
			payload.port_modes, payload.wifi, payload.policy
		).then(function(res) {
			var closeBtn = E('button', { 'type': 'button', 'class': 'cbi-button' }, [ _('Close') ]);
			closeBtn.addEventListener('click', ui.hideModal);

			ui.showModal(_('OpenWrt Subsystems for ') + net.name, [
				E('p', { 'class': 'uos-sub', 'style': 'margin-bottom:10px' }, [
					_('Without this intent layer, configuring this network manually requires coordinating network, switch_vlan, dhcp, firewall, and wireless:')
				]),
				E('pre', { 'class': 'uos-code' }, [
					(res.uci_commands && res.uci_commands.length)
						? res.uci_commands.join('\n')
						: ('interface=' + net.id + ' device=' + net.device + ' zone=' + net.zone)
				]),
				E('div', { 'style': 'display:flex;justify-content:flex-end;margin-top:12px' }, [ closeBtn ])
			]);
		});
	},

	confirmDelete: function(net) {
		var self = this;
		var delBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-negative' }, [ _('Delete Network') ]);
		var cancelBtn = E('button', { 'type': 'button', 'class': 'cbi-button' }, [ _('Cancel') ]);
		cancelBtn.addEventListener('click', ui.hideModal);
		delBtn.addEventListener('click', function() {
			delBtn.disabled = true;
			callDeleteNetwork(net.id).then(function(res) {
				ui.hideModal();
				if (res.ok)
					self.startConfirmTimer(res.token, res.rollback_seconds, false);
				else
					ui.addNotification(null, E('p', {}, [ (res.errors || []).join(', ') ]), 'error');
			});
		});

		ui.showModal(_('Delete Network: ') + net.name, [
			E('p', {}, [
				_('This will remove VLAN %s, bridge br-%s, DHCP pool, firewall zone/rules, and any attached Wi-Fi SSID.').format(
					String(net.vlan_id || '-'), net.id
				)
			]),
			E('div', { 'style': 'display:flex;justify-content:flex-end;gap:8px;margin-top:14px' }, [ cancelBtn, delBtn ])
		]);
	},

	renderBody: function() {
		var root = document.getElementById('uos-root');
		if (!root || !this.state) return;
		root.innerHTML = '';

		var self = this;
		var st = this.state;
		var networks = st.networks || [];
		var vlanCount = networks.filter(function(n) { return n.role === 'vlan'; }).length;
		var totalClients = networks.reduce(function(acc, n) { return acc + (n.live ? (n.live.clients || 0) : 0); }, 0);

		var createBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-add' }, [ '+ ' + _('Create Network') ]);
		createBtn.addEventListener('click', function() { self.openNetworkModal(null); });

		var refreshBtn = E('button', { 'type': 'button', 'class': 'cbi-button' }, [ _('Refresh') ]);
		refreshBtn.addEventListener('click', function() { self.refreshState(); });

		root.appendChild(E('div', { 'class': 'uos-header' }, [
			E('div', {}, [
				E('h2', {}, [ _('Unified Networks & VLANs') ]),
				E('p', { 'class': 'uos-sub' }, [
					_('Manage LANs, VLANs, DHCP pools, switch ports, and isolation presets from one place.')
				]),
				E('div', { 'class': 'uos-hw-bar' }, [
					E('span', { 'class': 'uos-pill' }, [
						_('Switch: ') + (st.topology.switch_name || 'none') + ' (' + st.topology.driver + ')'
					]),
					E('span', { 'class': 'uos-pill' }, [
						_('CPU Port: ') + st.topology.base_ifname + ' (port ' + st.topology.cpu_port + 't)'
					]),
					E('span', { 'class': 'uos-pill' }, [
						_('Radios: ') + ((st.radios || []).map(function(r) { return r.name + ' (' + r.band + ')'; }).join(', ') || 'none')
					])
				])
			]),
			E('div', { 'class': 'uos-head-actions' }, [ refreshBtn, createBtn ])
		]));

		if (st.pending_confirm || this.pendingToken) {
			var keepBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-apply' }, [ _('Keep Changes') ]);
			keepBtn.addEventListener('click', function() {
				callConfirmApply(self.pendingToken || '').then(function() {
					if (self.countdownTimer) clearInterval(self.countdownTimer);
					self.pendingToken = null;
					self.refreshState();
				});
			});
			var revertBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-negative' }, [ _('Revert Now') ]);
			revertBtn.addEventListener('click', function() {
				callRollbackApply().then(function() {
					if (self.countdownTimer) clearInterval(self.countdownTimer);
					self.pendingToken = null;
					setTimeout(function() { self.refreshState(); }, 1500);
				});
			});

			root.appendChild(E('div', { 'class': 'uos-banner' }, [
				E('div', {}, [
					E('strong', {}, [ _('Pending confirmation — ') ]),
					_('Changes will automatically revert in '),
					E('strong', { 'id': 'uos-countdown' }, [ (this.countdownLeft || 60) + 's' ]),
					_(' if you do not confirm.')
				]),
				E('div', { 'style': 'display:flex;gap:8px' }, [ revertBtn, keepBtn ])
			]));
		}

		root.appendChild(E('div', { 'class': 'uos-cards' }, [
			E('div', { 'class': 'u-card' }, [
				E('div', { 'class': 'u-card-title' }, [ _('Total Networks') ]),
				E('div', { 'class': 'u-card-metric' }, [ String(networks.length) ]),
				E('div', { 'class': 'u-card-sub' }, [ _('LAN, VLANs, and WAN uplinks') ])
			]),
			E('div', { 'class': 'u-card' }, [
				E('div', { 'class': 'u-card-title' }, [ _('Custom VLANs') ]),
				E('div', { 'class': 'u-card-metric' }, [ String(vlanCount) ]),
				E('div', { 'class': 'u-card-sub' }, [ _('802.1Q segments on ') + (st.topology.switch_name || 'switch') ])
			]),
			E('div', { 'class': 'u-card' }, [
				E('div', { 'class': 'u-card-title' }, [ _('Active DHCP Leases') ]),
				E('div', { 'class': 'u-card-metric' }, [ String(totalClients) ]),
				E('div', { 'class': 'u-card-sub' }, [ _('Across all local networks') ])
			])
		]));

		/* Physical Switch Port Strip */
		var strip = E('div', { 'class': 'uos-ports-strip' }, [
			E('strong', { 'style': 'font-size:0.85rem;margin-right:4px' }, [ _('Physical Switch Ports:') ])
		]);
		(st.topology.ports || []).forEach(function(port) {
			var members = [];
			networks.forEach(function(n) {
				var pm = n.port_modes && n.port_modes[String(port.num)];
				if (pm === 'untagged') members.push(n.name + ' (U)');
				else if (pm === 'tagged') members.push(n.name + ' (T)');
			});
			strip.appendChild(E('div', { 'class': 'uos-port-chip' + (port.up ? ' up' : '') }, [
				E('div', { 'class': 'uos-port-title' }, [
					port.label,
					E('span', { 'class': 'uos-dot' + (port.up ? ' up' : '') })
				]),
				E('div', { 'style': 'font-size:0.76rem;color:var(--u-text-2)' }, [
					(port.up ? (port.speed || 'Up') : _('Down')) + (port.pvid ? (' · PVID ' + port.pvid) : '')
				]),
				E('div', { 'style': 'font-size:0.75rem;color:var(--u-accent)' }, [
					members.length ? members.join(', ') : _('No VLANs')
				])
			]));
		});
		root.appendChild(strip);

		/* Networks Table */
		var tbody = E('tbody', {});
		networks.forEach(function(net) {
			var pinfo = presetInfo(net.preset);
			var portTags = [];
			(st.topology.ports || []).forEach(function(port) {
				var m = net.port_modes && net.port_modes[String(port.num)];
				if (m === 'untagged' || m === 'tagged')
					portTags.push(E('span', { 'class': 'uos-pill' }, [
						'P' + port.num + ': ' + (m === 'untagged' ? 'Untagged' : 'Tagged')
					]));
			});
			(net.ssids || []).forEach(function(w) {
				portTags.push(E('span', { 'class': 'uos-pill accent' }, [
					'Wi-Fi: ' + w.ssid + (w.disabled ? ' (off)' : '')
				]));
				if (w.hidden)
					portTags.push(E('span', { 'class': 'uos-pill' }, [ _('Hidden SSID') ]));
			});
			if (!portTags.length)
				portTags.push(E('span', { 'class': 'uos-pill' }, [ net.device || '—' ]));

			var actions = E('div', { 'class': 'uos-row-actions' });
			var inspectBtn = E('button', { 'type': 'button', 'class': 'cbi-button' }, [ _('Inspect UCI') ]);
			inspectBtn.addEventListener('click', function() { self.openInspectModal(net); });
			actions.appendChild(inspectBtn);

			if (net.role !== 'wan') {
				var editBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-edit' }, [ _('Edit') ]);
				editBtn.addEventListener('click', function() { self.openNetworkModal(net); });
				actions.appendChild(editBtn);
			}
			if (!net.core) {
				var delBtn = E('button', { 'type': 'button', 'class': 'cbi-button cbi-button-negative' }, [ _('Delete') ]);
				delBtn.addEventListener('click', function() { self.confirmDelete(net); });
				actions.appendChild(delBtn);
			}

			tbody.appendChild(E('tr', {}, [
				E('td', {}, [
					E('div', { 'class': 'uos-net-name' }, [
						E('span', { 'class': 'uos-dot' + (net.live && net.live.up ? ' up' : '') }),
						net.name
					]),
					E('div', { 'class': 'uos-net-id' }, [
						net.id + (net.device ? (' · ' + net.device) : '')
					])
				]),
				E('td', {}, [
					net.vlan_id ? E('span', { 'class': 'uos-pill accent' }, [ 'VLAN ' + net.vlan_id ]) : '—'
				]),
				E('td', {}, [
					E('span', { 'class': 'uos-pill ' + pinfo.badge }, [ pinfo.title ])
				]),
				E('td', {}, [
					E('div', { 'class': 'uos-mono' }, [ net.subnet || _('DHCP / Dynamic') ]),
					E('div', { 'style': 'font-size:0.76rem;color:var(--u-text-3)' }, [
						net.dhcp_enabled
							? _('DHCP pool: +%s (%s)').format(net.dhcp.start || '100', net.dhcp.limit || '150')
							: (net.role === 'wan' ? _('Client') : _('DHCP Off'))
					])
				]),
				E('td', {}, [ E('div', { 'class': 'uos-tags' }, portTags) ]),
				E('td', {}, [
					net.live && net.live.clients ? String(net.live.clients) : '0'
				]),
				E('td', {}, [ actions ])
			]));
		});

		root.appendChild(E('div', { 'class': 'uos-table-card' }, [
			E('div', { 'class': 'uos-table-wrap' }, [
				E('table', { 'class': 'uos-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, [ _('Network') ]),
							E('th', {}, [ _('VLAN') ]),
							E('th', {}, [ _('Preset') ]),
							E('th', {}, [ _('Subnet / DHCP') ]),
							E('th', {}, [ _('Ports & Wi-Fi') ]),
							E('th', {}, [ _('Clients') ]),
							E('th', { 'style': 'text-align:right' }, [ _('Actions') ])
						])
					]),
					tbody
				])
			])
		]));
	},

	render: function(state) {
		this.state = state;
		var container = E('div', { 'class': 'uos-wrap', 'id': 'uos-root' });
		setTimeout(L.bind(this.renderBody, this), 0);
		return container;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
