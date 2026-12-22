'use strict';

import * as compiler from 'uniwrt_os.compiler';

const state = {
	topology: {
		driver: 'swconfig',
		switch_name: 'switch0',
		cpu_port: 6,
		base_ifname: 'eth0',
		ports: [
			{ num: 1, role: 'lan' },
			{ num: 0, role: 'wan' }
		]
	},
	radios: [{ name: 'radio0' }],
	networks: [
		{
			id: 'lan',
			name: 'Default LAN',
			role: 'lan',
			vlan_id: 1,
			subnet: '192.168.1.1/24',
			zone: 'lan'
		},
		{
			id: 'iot',
			name: 'IoT',
			role: 'vlan',
			vlan_id: 20,
			subnet: '192.168.20.1/24',
			zone: 'iot'
		},
		{
			id: 'wan',
			name: 'WAN',
			role: 'wan',
			vlan_id: 2,
			subnet: '',
			zone: 'wan'
		}
	],
	ssids: [
		{
			section: 'default_radio0',
			network: 'lan',
			mode: 'ap',
			ssid: 'OpenWrt',
			encryption: 'none',
			isolate: false
		},
		{
			section: 'wifinet_iot',
			network: 'iot',
			mode: 'ap',
			ssid: 'IoT',
			encryption: 'psk2',
			isolate: true,
			hidden: false
		}
	]
};

let failures = 0;

function expect(name, condition) {
	if (condition)
		print('PASS ' + name + '\n');
	else {
		print('FAIL ' + name + '\n');
		failures++;
	}
}

function has_value(values, expected) {
	for (let value in values)
		if (value == expected) return true;
	return false;
}

function guest_params() {
	return {
		mode: 'create',
		name: 'Guest WiFi',
		vlan_id: 30,
		subnet: '192.168.30.1/24',
		preset: 'guest',
		dhcp_enabled: true,
		dhcp_start: '100',
		dhcp_limit: '150',
		port_modes: { '1': 'tagged' },
		wifi: {
			enabled: true,
			device: 'radio0',
			ssid: 'Guest WiFi',
			key: 'testpass123',
			isolate: true,
			hidden: false
		},
		policy: {
			internet: true,
			router_access: 'dhcp_dns',
			allow_to: [],
			allow_from: []
		}
	};
}

function iot_edit_params() {
	return {
		mode: 'edit',
		id: 'iot',
		name: 'IoT',
		vlan_id: 20,
		subnet: '192.168.20.1/24',
		preset: 'iot',
		dhcp_enabled: true,
		port_modes: {},
		wifi: {
			enabled: true,
			section: 'wifinet_iot',
			device: 'radio0',
			ssid: 'IoT',
			key: '',
			isolate: true,
			hidden: false
		},
		policy: {
			internet: true,
			router_access: 'dhcp_dns',
			allow_to: [],
			allow_from: ['lan']
		}
	};
}

let switch_ports = compiler.parse_switch_ports_str('1t 0 6t', 6);
expect('swconfig ports exclude CPU and retain tag mode',
	switch_ports['1'] == 'tagged' && switch_ports['0'] == 'untagged');
expect('swconfig port output is ordered and includes tagged CPU',
	compiler.build_switch_ports_str(switch_ports, 6) == '0 1t 6t');

let guest = compiler.compile_plan(guest_params(), state);
if (!guest.valid)
	print('Guest plan errors: ' + join('; ', guest.errors) + '\n');
expect('valid Guest plan compiles',
	guest.valid && guest.id == 'guest_wifi' && guest.vlan_if == 'eth0.30');
expect('Guest plan carries tagged port and DHCP/DNS-only policy',
	guest.ports_str == '1t 6t' &&
	has_value(guest.uci_commands, "uci add firewall forwarding: guest_wifi -> WAN") &&
	has_value(guest.uci_commands, 'uci add firewall router rules: DHCP+DNS'));
expect('Guest plan keeps Wi-Fi isolation and WPA2',
	guest.wifi.isolate == '1' && guest.wifi.encryption == 'psk2' &&
	guest.wifi.hidden == '0');
let guest_dhcp_updates = compiler.dhcp_config_options(guest);
expect('enabled DHCP explicitly enables the IPv4 DHCP server',
	guest_dhcp_updates.interface == guest.id && guest_dhcp_updates.dhcpv4 == 'server' &&
	guest_dhcp_updates.start == guest.dhcp_range.start &&
	guest_dhcp_updates.limit == guest.dhcp_range.limit);

let no_dhcp_params = guest_params();
no_dhcp_params.dhcp_enabled = false;
let no_dhcp = compiler.compile_plan(no_dhcp_params, state);
let no_dhcp_updates = compiler.dhcp_config_options(no_dhcp);
expect('disabled DHCP disables IPv4 serving and ignores the interface',
	no_dhcp.valid && no_dhcp_updates.dhcpv4 == 'disabled' &&
	no_dhcp_updates.ignore == '1' && !('start' in no_dhcp_updates));

let guest_wifi_updates = compiler.wifi_config_options(guest);
expect('new Wi-Fi passphrase is included in UCI updates',
	guest_wifi_updates.encryption == 'psk2' && guest_wifi_updates.key == 'testpass123' &&
	guest_wifi_updates.hidden == '0');

let hidden_wifi_params = guest_params();
hidden_wifi_params.wifi.hidden = true;
let hidden_wifi = compiler.compile_plan(hidden_wifi_params, state);
let hidden_wifi_updates = compiler.wifi_config_options(hidden_wifi);
expect('hidden SSID is included in generated wireless options',
	hidden_wifi.valid && hidden_wifi.wifi.hidden == '1' &&
	hidden_wifi_updates.hidden == '1');

let open_wifi_params = guest_params();
open_wifi_params.wifi.key = '';
let open_wifi = compiler.compile_plan(open_wifi_params, state);
let open_wifi_updates = compiler.wifi_config_options(open_wifi);
expect('blank passphrase on create remains explicitly open',
	open_wifi.valid && open_wifi.wifi.encryption == 'none' && open_wifi_updates.key == null);

let edit_wifi = compiler.compile_plan(iot_edit_params(), state);
let edit_wifi_updates = compiler.wifi_config_options(edit_wifi);
expect('blank passphrase on edit preserves existing WPA2 security and key',
	edit_wifi.valid && edit_wifi.wifi.encryption == 'psk2' &&
	edit_wifi.wifi.preserve_key && !('key' in edit_wifi_updates) &&
	has_value(edit_wifi.uci_commands, 'uci keep wireless.wifinet_iot.key (existing passphrase unchanged)'));

state.ssids[1].hidden = true;
let hidden_edit_params = iot_edit_params();
hidden_edit_params.wifi.hidden = true;
let hidden_edit = compiler.compile_plan(hidden_edit_params, state);
expect('hidden SSID setting can be retained during edit',
	hidden_edit.valid && hidden_edit.wifi.hidden == '1' &&
	compiler.wifi_config_options(hidden_edit).hidden == '1');
state.ssids[1].hidden = false;

state.ssids[1].encryption = 'none';
let open_edit = compiler.compile_plan(iot_edit_params(), state);
let open_edit_updates = compiler.wifi_config_options(open_edit);
expect('blank passphrase preserves an existing open SSID',
	open_edit.valid && open_edit.wifi.preserve_key && open_edit.wifi.encryption == 'none' &&
	!('key' in open_edit_updates));
state.ssids[1].encryption = 'psk2';

let changed_wifi_params = iot_edit_params();
changed_wifi_params.wifi.key = 'newpass123';
let changed_wifi = compiler.compile_plan(changed_wifi_params, state);
let changed_wifi_updates = compiler.wifi_config_options(changed_wifi);
expect('new passphrase on edit replaces the existing key',
	changed_wifi.valid && changed_wifi.wifi.encryption == 'psk2' &&
	!changed_wifi.wifi.preserve_key && changed_wifi_updates.key == 'newpass123');

let invalid_wifi_params = iot_edit_params();
invalid_wifi_params.wifi.section = 'default_radio0';
let invalid_wifi = compiler.compile_plan(invalid_wifi_params, state);
expect('editing cannot target another network Wi-Fi section',
	!invalid_wifi.valid && has_value(invalid_wifi.errors,
		'Selected Wi-Fi interface is not an access point attached to this network.'));

let overlap_params = guest_params();
overlap_params.subnet = '192.168.1.30/24';
let overlap = compiler.compile_plan(overlap_params, state);
expect('overlapping subnet is rejected',
	!overlap.valid && has_value(overlap.errors,
		'Subnet 192.168.1.30/24 overlaps with "Default LAN" (192.168.1.1/24).'));

let duplicate_vlan_params = guest_params();
duplicate_vlan_params.vlan_id = 20;
let duplicate_vlan = compiler.compile_plan(duplicate_vlan_params, state);
expect('duplicate VLAN ID is rejected',
	!duplicate_vlan.valid && has_value(duplicate_vlan.errors,
		'VLAN ID 20 is already used by "IoT" (iot).'));

let invalid_peer_params = guest_params();
invalid_peer_params.policy.allow_to = ['missing'];
let invalid_peer = compiler.compile_plan(invalid_peer_params, state);
expect('unknown policy peer is rejected',
	!invalid_peer.valid && has_value(invalid_peer.errors,
		'Network access refers to an unavailable network: missing'));

let directional_params = guest_params();
directional_params.preset = 'custom';
directional_params.wifi.enabled = false;
directional_params.policy = {
	internet: false,
	router_access: 'management',
	allow_to: ['iot'],
	allow_from: ['lan']
};
let directional = compiler.compile_plan(directional_params, state);
if (!directional.valid)
	print('Directional plan errors: ' + join('; ', directional.errors) + '\n');
expect('custom directional rules compile into separate forwardings',
	directional.valid &&
	has_value(directional.uci_commands, 'uci add firewall forwarding: guest_wifi -> iot') &&
	has_value(directional.uci_commands, 'uci add firewall forwarding: lan -> guest_wifi') &&
	has_value(directional.uci_commands, 'uci add firewall router rules: DHCP+DNS+LuCI+SSH'));

let wan_edit_params = guest_params();
wan_edit_params.mode = 'edit';
wan_edit_params.id = 'wan';
wan_edit_params.name = 'WAN';
let wan_edit = compiler.compile_plan(wan_edit_params, state);
expect('WAN edit is rejected',
	!wan_edit.valid && has_value(wan_edit.errors,
		'WAN interfaces cannot be edited from the VLAN wizard.'));

expect('network and broadcast addresses are rejected',
	compiler.parse_cidr('192.168.30.0/24') == null &&
	compiler.parse_cidr('192.168.30.255/24') == null);

if (failures)
	throw sprintf('%d UniWRT OS compiler test(s) failed', failures);

print('All UniWRT OS compiler tests passed.\n');
