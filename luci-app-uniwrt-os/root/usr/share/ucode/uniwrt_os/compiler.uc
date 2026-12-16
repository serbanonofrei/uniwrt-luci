'use strict';

export function sanitize_id(name) {
	let s = lc(trim('' + (name ?? '')));
	s = replace(s, /[^a-z0-9_]+/g, '_');
	s = replace(s, /^_+|_+$/g, '');
	if (length(s) > 11)
		s = substr(s, 0, 11);
	return s;
}

export function parse_cidr(cidr) {
	let m = match(trim('' + (cidr ?? '')), /^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\/([0-9]{1,2})$/);
	if (!m) return null;

	let o1 = int(m[1]), o2 = int(m[2]), o3 = int(m[3]), o4 = int(m[4]), pfx = int(m[5]);
	if (o1 > 255 || o2 > 255 || o3 > 255 || o4 > 255 || pfx < 16 || pfx > 30)
		return null;

	let ip_int = ((o1 * 256 + o2) * 256 + o3) * 256 + o4;
	let host_bits = 32 - pfx;
	let size = 1 << host_bits;
	let mask_int = (0xffffffff - (size - 1));
	let net_int = ip_int & mask_int;
	let bcast_int = net_int + size - 1;

	if (ip_int == net_int || ip_int == bcast_int)
		return null;

	let fmt_ip = (v) => sprintf('%d.%d.%d.%d', (v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255);

	return {
		cidr: sprintf('%d.%d.%d.%d/%d', o1, o2, o3, o4, pfx),
		ip: sprintf('%d.%d.%d.%d', o1, o2, o3, o4),
		prefix: pfx,
		ip_int: ip_int,
		net_int: net_int,
		bcast_int: bcast_int,
		network_cidr: fmt_ip(net_int) + '/' + pfx,
		size: size
	};
}

export function subnets_overlap(a, b) {
	return !(a.bcast_int < b.net_int || b.bcast_int < a.net_int);
}

export function default_dhcp_range(parsed) {
	let usable = parsed.size - 2;
	let host_offset = parsed.ip_int - parsed.net_int;
	let start = (usable >= 200) ? 100 : (usable >= 20 ? 10 : 2);
	if (start <= host_offset)
		start = host_offset + 1;
	let max_limit = usable - start + 1;
	let limit = (usable >= 200 && max_limit >= 150) ? 150 : max_limit;
	if (limit < 1) limit = 1;
	return { start: '' + start, limit: '' + limit, leasetime: '12h' };
}

export function parse_switch_ports_str(str, cpu_port) {
	let res = {};
	for (let tok in split(trim('' + (str ?? '')), /[[:space:]]+/)) {
		if (!length(tok)) continue;
		let m = match(tok, /^([0-9]+)(t?)$/);
		if (!m) continue;
		if (int(m[1]) == cpu_port) continue;
		res[m[1]] = (m[2] == 't') ? 'tagged' : 'untagged';
	}
	return res;
}

export function build_switch_ports_str(port_modes, cpu_port) {
	let tokens = [];
	let nums = sort(keys(port_modes), (a, b) => int(a) - int(b));
	for (let p in nums) {
		let mode = port_modes[p];
		if (mode == 'untagged')
			push(tokens, '' + int(p));
		else if (mode == 'tagged')
			push(tokens, int(p) + 't');
	}
	push(tokens, cpu_port + 't');
	return join(' ', tokens);
}

export function wifi_config_options(plan) {
	let w = plan.wifi;
	let options = {
		device: w.device,
		network: plan.id,
		mode: 'ap',
		ssid: w.ssid,
		encryption: w.encryption,
		isolate: w.isolate,
		hidden: w.hidden,
		disabled: '0'
	};
	if (!w.preserve_key)
		options.key = length(w.key) ? w.key : null;
	return options;
}

export function dhcp_config_options(plan) {
	let options = {
		interface: plan.id,
		dhcpv4: plan.dhcp_enabled ? 'server' : 'disabled',
		ignore: plan.dhcp_enabled ? null : '1'
	};
	if (plan.dhcp_enabled) {
		options.start = plan.dhcp_range.start;
		options.limit = plan.dhcp_range.limit;
		options.leasetime = plan.dhcp_range.leasetime;
	}
	return options;
}

export function compile_plan(params, state) {
	let errors = [];
	let warnings = [];
	let is_edit = (params.mode == 'edit');

	let net_id = is_edit ? trim('' + (params.id ?? '')) : sanitize_id(params.name);
	let friendly_name = trim('' + (params.name ?? ''));
	if (!length(friendly_name))
		push(errors, 'Network name is required.');
	if (!is_edit) {
		if (!length(net_id) || match(net_id, /^[0-9]/))
			net_id = 'net_' + (length(net_id) ? net_id : 'vlan');
		if (length(net_id) > 11)
			net_id = substr(net_id, 0, 11);
		if (net_id == 'lan' || net_id == 'wan' || net_id == 'wan6' || net_id == 'wwan' || net_id == 'loopback')
			push(errors, 'Network name conflicts with a reserved interface (' + net_id + ').');
	}

	let existing_net = null;
	for (let n in state.networks) {
		if (n.id == net_id) existing_net = n;
	}
	if (!is_edit && existing_net)
		push(errors, 'An interface named "' + net_id + '" already exists.');
	if (is_edit && !existing_net)
		push(errors, 'Network "' + net_id + '" does not exist.');
	if (is_edit && existing_net && existing_net.role == 'wan')
		push(errors, 'WAN interfaces cannot be edited from the VLAN wizard.');
	if (is_edit && existing_net && existing_net.zone) {
		for (let n in state.networks)
			if (n.id != net_id && n.zone == existing_net.zone)
				push(errors, 'Network "' + net_id + '" shares firewall zone "' + existing_net.zone + '" with "' + n.id + '" and cannot have a separate policy.');
	}
	let zone_name = (is_edit && existing_net && existing_net.zone) ? existing_net.zone : net_id;

	let vlan_id = int(params.vlan_id ?? 0);
	if (is_edit && existing_net && existing_net.id == 'lan') {
		vlan_id = existing_net.vlan_id ?? 1;
	} else {
		if (vlan_id < 2 || vlan_id > 4094)
			push(errors, 'VLAN ID must be between 2 and 4094.');
		for (let n in state.networks) {
			if (n.id != net_id && n.vlan_id == vlan_id)
				push(errors, 'VLAN ID ' + vlan_id + ' is already used by "' + n.name + '" (' + n.id + ').');
		}
	}

	let parsed_sub = parse_cidr(params.subnet);
	if (!parsed_sub) {
		push(errors, 'Subnet must be a valid host IPv4 CIDR between /16 and /30 (for example 192.168.20.1/24).');
	} else {
		for (let n in state.networks) {
			if (n.id == net_id || !length(n.subnet)) continue;
			let other = parse_cidr(n.subnet);
			if (other && subnets_overlap(parsed_sub, other))
				push(errors, 'Subnet ' + parsed_sub.cidr + ' overlaps with "' + n.name + '" (' + n.subnet + ').');
		}
	}

	let preset = params.preset ?? 'iot';
	if (!(preset in ['trusted', 'guest', 'iot', 'isolated', 'custom']))
		push(errors, 'Invalid isolation preset: ' + preset);

	let requested_policy = params.policy ?? {};
	if (requested_policy.internet != null && type(requested_policy.internet) != 'bool')
		push(errors, 'Internet access must be enabled or disabled.');
	let policy = {
		internet: requested_policy.internet != null ? (requested_policy.internet == true) : (preset in ['trusted', 'guest', 'iot']),
		router_access: requested_policy.router_access ?? ((preset == 'trusted') ? 'all' : 'dhcp_dns'),
		allow_to: type(requested_policy.allow_to) == 'array'
			? requested_policy.allow_to
			: ((preset == 'trusted') ? [ 'lan' ] : []),
		allow_from: type(requested_policy.allow_from) == 'array'
			? requested_policy.allow_from
			: ((preset in ['trusted', 'iot']) ? [ 'lan' ] : [])
	};
	if (!(policy.router_access in ['all', 'management', 'dhcp_dns', 'none']))
		push(errors, 'Invalid router access policy.');

	let available_networks = {};
	for (let n in state.networks)
		if (n.id != net_id && n.role != 'wan' && n.zone)
			available_networks[n.id] = n;
	for (let key in [ 'allow_to', 'allow_from' ]) {
		let seen = {};
		for (let peer_id in policy[key]) {
			if (type(peer_id) != 'string')
				push(errors, 'Network access identifiers must be strings.');
			else if (!(peer_id in available_networks))
				push(errors, 'Network access refers to an unavailable network: ' + peer_id);
			else if (peer_id in seen)
				push(errors, 'Network access contains a duplicate network: ' + peer_id);
			else
				seen[peer_id] = true;
		}
	}

	let dhcp_enabled = (params.dhcp_enabled != false);
	let dhcp_range = parsed_sub ? default_dhcp_range(parsed_sub) : { start: '100', limit: '150', leasetime: '12h' };
	if (params.dhcp_start && match('' + params.dhcp_start, /^[0-9]+$/))
		dhcp_range.start = '' + int(params.dhcp_start);
	if (params.dhcp_limit && match('' + params.dhcp_limit, /^[0-9]+$/))
		dhcp_range.limit = '' + int(params.dhcp_limit);

	let port_modes = {};
	let valid_port_nums = {};
	for (let p in state.topology.ports)
		valid_port_nums['' + p.num] = p;

	let raw_pm = params.port_modes ?? {};
	let management_affected = false;
	for (let pnum, pinfo in valid_port_nums) {
		let m = raw_pm[pnum] ?? 'off';
		if (!(m in ['off', 'tagged', 'untagged']))
			push(errors, 'Invalid port mode for port ' + pnum);
		port_modes[pnum] = m;

		if (pinfo.role == 'wan' && m != 'off')
			push(warnings, 'Port ' + pnum + ' is your WAN port. Modifying it may disrupt internet connectivity.');
		if (pinfo.role == 'lan' && net_id != 'lan' && m == 'untagged') {
			management_affected = true;
			push(warnings, 'Port ' + pnum + ' will be moved from Default LAN (untagged) to "' + friendly_name + '". Wired clients on Port ' + pnum + ' will switch to this VLAN.');
		}
	}
	if (net_id == 'lan') {
		management_affected = true;
		if (policy.router_access == 'none' || policy.router_access == 'dhcp_dns') {
			push(warnings, 'Default LAN will no longer be able to access LuCI or SSH. Keep a working management path before applying.');
		}
		if (existing_net && parsed_sub && existing_net.subnet != parsed_sub.cidr)
			push(warnings, 'Changing Default LAN IP to ' + parsed_sub.ip + ' will change the router web/SSH address.');
	}
	if (policy.router_access == 'none' && dhcp_enabled)
		push(warnings, 'Router services are blocked, including DHCP and DNS. Clients on this network may not receive an address or resolve names.');

	let wifi_cfg = null;
	if (params.wifi && params.wifi.enabled) {
		let ssid_name = trim('' + (params.wifi.ssid ?? ''));
		let psk = '' + (params.wifi.key ?? '');
		let existing_wifi = null;
		let requested_section = '' + (params.wifi.section ?? '');
		if (length(requested_section)) {
			for (let s in state.ssids ?? [])
				if (s.section == requested_section)
					existing_wifi = s;
			if (!existing_wifi || existing_wifi.network != net_id || existing_wifi.mode != 'ap')
				push(errors, 'Selected Wi-Fi interface is not an access point attached to this network.');
		}
		let preserve_key = !length(psk) && existing_wifi != null;
		if (!length(ssid_name) || length(ssid_name) > 32)
			push(errors, 'Wi-Fi SSID must be 1–32 characters.');
		if (length(psk) > 0 && (length(psk) < 8 || length(psk) > 63))
			push(errors, 'Wi-Fi passphrase must be 8–63 characters (or empty for open network).');
		if (length(psk) == 0 && (!preserve_key || existing_wifi.encryption == 'none'))
			push(warnings, 'Wi-Fi SSID "' + ssid_name + '" has no passphrase (open network).');
		let radio = params.wifi.device ?? (length(state.radios) ? state.radios[0].name : 'radio0');
		wifi_cfg = {
			section: existing_wifi ? existing_wifi.section : ('wifinet_' + net_id),
			device: radio,
			ssid: ssid_name,
			encryption: preserve_key ? (existing_wifi.encryption ?? 'none') : (length(psk) > 0 ? 'psk2' : 'none'),
			key: psk,
			preserve_key: preserve_key,
			isolate: (params.wifi.isolate == true || preset == 'guest') ? '1' : '0',
			hidden: params.wifi.hidden == true ? '1' : '0'
		};
	}

	let br_name = (net_id == 'lan') ? 'br-lan' : ('br-' + net_id);
	let vlan_if = state.topology.base_ifname + '.' + vlan_id;
	let ports_str = build_switch_ports_str(port_modes, state.topology.cpu_port);
	let cmds = [];

	if (state.topology.driver == 'swconfig')
		push(cmds, sprintf("uci set network.<switch_vlan_%d>.ports='%s'", vlan_id, ports_str));
	push(cmds, sprintf("uci set network.%s_dev=device && name='%s' type='bridge' ports='%s'", net_id, br_name, vlan_if));
	push(cmds, sprintf("uci set network.%s=interface && device='%s' proto='static' ipaddr='%s'", net_id, br_name, parsed_sub ? parsed_sub.cidr : ''));
	if (dhcp_enabled)
		push(cmds, sprintf("uci set dhcp.%s=dhcp && interface='%s' start='%s' limit='%s' leasetime='%s'", net_id, net_id, dhcp_range.start, dhcp_range.limit, dhcp_range.leasetime));
	else
		push(cmds, sprintf("uci set dhcp.%s.ignore='1'", net_id));

	if (net_id != 'lan') {
		let z_in = (preset == 'trusted') ? 'ACCEPT' : 'REJECT';
		let z_fwd = (preset == 'trusted') ? 'ACCEPT' : 'REJECT';
		push(cmds, sprintf("uci set firewall.zone_%s=zone && name='%s' network='%s' input='%s' output='ACCEPT' forward='%s'", zone_name, zone_name, net_id, z_in, z_fwd));
	}
	push(cmds, sprintf("uci set firewall.%s.input='%s'", zone_name, policy.router_access == 'all' ? 'ACCEPT' : 'REJECT'));
	if (policy.internet)
		push(cmds, sprintf("uci add firewall forwarding: %s -> WAN", zone_name));
	for (let peer_id in policy.allow_to) {
		let peer_zone = peer_id;
		for (let n in state.networks)
			if (n.id == peer_id && n.zone) peer_zone = n.zone;
		push(cmds, sprintf("uci add firewall forwarding: %s -> %s", zone_name, peer_zone));
	}
	for (let peer_id in policy.allow_from) {
		let peer_zone = peer_id;
		for (let n in state.networks)
			if (n.id == peer_id && n.zone) peer_zone = n.zone;
		push(cmds, sprintf("uci add firewall forwarding: %s -> %s", peer_zone, zone_name));
	}
	if (policy.router_access in ['management', 'dhcp_dns'])
		push(cmds, sprintf("uci add firewall router rules: DHCP%sDNS%s", dhcp_enabled ? '+' : '', policy.router_access == 'management' ? '+LuCI+SSH' : ''));
	if (wifi_cfg) {
		push(cmds, sprintf("uci set wireless.%s=wifi-iface && device='%s' network='%s' mode='ap' ssid='%s' encryption='%s'", wifi_cfg.section, wifi_cfg.device, net_id, wifi_cfg.ssid, wifi_cfg.encryption));
		if (wifi_cfg.preserve_key)
			push(cmds, 'uci keep wireless.' + wifi_cfg.section + '.key (existing passphrase unchanged)');
	}

	return {
		valid: (length(errors) == 0),
		errors: errors,
		warnings: warnings,
		management_affected: management_affected,
		id: net_id,
		zone_name: zone_name,
		name: friendly_name,
		is_edit: is_edit,
		vlan_id: vlan_id,
		br_name: br_name,
		vlan_if: vlan_if,
		parsed_sub: parsed_sub,
		preset: preset,
		policy: policy,
		dhcp_enabled: dhcp_enabled,
		dhcp_range: dhcp_range,
		port_modes: port_modes,
		ports_str: ports_str,
		wifi: wifi_cfg,
		uci_commands: cmds
	};
}
