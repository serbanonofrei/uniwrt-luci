# 001 — Unified Networks / VLAN POC

**Status:** Initial implementation, editable inter-network policy controls, and
a fixture-driven compiler test harness are present. Core `swconfig` preview,
apply, confirmation, manual rollback, and timed rollback are verified on hardware.
A Wi-Fi-attached live test was attempted and cleaned up; WPA2 persistence during
apply remains unresolved.

**Date:** 2026-12-02

**Branch:** `feat/uniwrt-os-networks`

## Goal

Add an on-router, intent-based LuCI layer for creating and managing networks,
VLANs, DHCP, firewall isolation presets, switch ports, and Wi-Fi SSID attachment
without requiring users to edit raw UCI directly.

## Confirmed decisions

- The new layer is a separate `luci-app-uniwrt-os` package in this repository.
- It is on-router first; off-router multi-node control is deferred.
- Unified Networks is the first POC milestone.
- Hardware support should grow from the current `swconfig` target toward DSA,
  rather than depending on raw switch configuration in the UI.
- Wi-Fi, tagged trunks, and untagged access ports are all in scope for the wizard.
- Standard LuCI menu items remain available for side-by-side comparison.
- Isolation presets are Trusted, Guest, IoT, and Isolated/Lab.
- Deployments require UCI backup and timed rollback.

## Implemented files

### Package

- [luci-app-uniwrt-os/Makefile](../../luci-app-uniwrt-os/Makefile)
- [luci-app-uniwrt-os/root/etc/config/uniwrt_os](../../luci-app-uniwrt-os/root/etc/config/uniwrt_os)
- [luci-app-uniwrt-os/root/usr/share/luci/menu.d/luci-app-uniwrt-os.json](../../luci-app-uniwrt-os/root/usr/share/luci/menu.d/luci-app-uniwrt-os.json)
- [luci-app-uniwrt-os/root/usr/share/rpcd/acl.d/luci-app-uniwrt-os.json](../../luci-app-uniwrt-os/root/usr/share/rpcd/acl.d/luci-app-uniwrt-os.json)
- [luci-app-uniwrt-os/root/usr/share/rpcd/ucode/uniwrt_os](../../luci-app-uniwrt-os/root/usr/share/rpcd/ucode/uniwrt_os)
- [luci-app-uniwrt-os/root/usr/share/ucode/uniwrt_os/compiler.uc](../../luci-app-uniwrt-os/root/usr/share/ucode/uniwrt_os/compiler.uc)
- [luci-app-uniwrt-os/htdocs/luci-static/resources/view/uniwrt-os/networks.js](../../luci-app-uniwrt-os/htdocs/luci-static/resources/view/uniwrt-os/networks.js)
- [luci-app-uniwrt-os/htdocs/luci-static/uniwrt-os/style.css](../../luci-app-uniwrt-os/htdocs/luci-static/uniwrt-os/style.css)
- [tests/test-uniwrt-os-compiler.uc](../../tests/test-uniwrt-os-compiler.uc)

## Implemented behavior

- Adds a LuCI menu entry under the UniWRT intent-layer namespace.
- Grants scoped read/write access for the UCI and `ubus` surfaces used by the app.
- Discovers `swconfig` topology from `/etc/board.json` and `swconfig`.
- Lists LAN, WAN, existing interfaces, VLAN metadata, DHCP, firewall zones,
  physical ports, radios, and attached Wi-Fi SSIDs.
- Creates, previews, edits, and deletes network interfaces.
- Allocates the next VLAN ID and suggests an IPv4 subnet.
- Validates VLAN IDs, CIDR values, overlapping subnets, reserved interface IDs,
  and DHCP/Wi-Fi input.
- Generates `network`, `dhcp`, `firewall`, and optional `wireless` UCI changes.
- Supports switching physical ports between off, tagged, and untagged modes.
- Supports assigning an optional Wi-Fi AP SSID to the network.
- Applies four isolation presets:
  Trusted, Guest, IoT, and Isolated/Lab.
- Edit mode exposes a per-network access policy: Internet, router service
  access, outbound reachability to other local networks, and inbound reachability
  from those networks.
- Presets are editable starting points; custom combinations are shown as Custom.
- Router-service choices cover all services, management (LuCI/SSH) plus
  DHCP/DNS, DHCP/DNS only, or none.
- Policy apply reconciles firewall zone forwardings involving the selected
  network and other local networks known to the app; unrelated VPN/other zones
  are preserved.
- The pure validation and plan compiler lives in `uniwrt_os.compiler`, separate
  from UCI/ubus access. Its fixture-driven test script covers the `swconfig`
  port map, generated Guest/custom policy plans, subnet/VLAN conflicts,
  unavailable policy peers, and WAN edit protection without committing UCI.
- The policy editor was visually checked on the existing IoT network. Its live
  state correctly showed Internet access, DHCP/DNS-only router access, and
  LAN-to-IoT access without saving changes.
- The Networks stylesheet URL now matches its installed `/luci-static/uniwrt-os/`
  location. The edit modal and directional matrix were checked in the browser
  with the stylesheet loaded.
- WAN and wireless WAN are identified as uplinks rather than custom networks.
- Selecting a preset updates the Wi-Fi client-isolation default as well as the
  network access policy: Guest enables isolation; other presets disable it.
- Provides a 60-second apply confirmation window and manual rollback action.
- Backs up `network`, `dhcp`, `firewall`, `wireless`, and `uniwrt_os` before apply.
- Renders UCI commands in the preview/confirmation UI for comparison.

## Not implemented

- DSA/bridge-vlan compiler support.
- Automated router deployment from this workspace.
- Package build/release integration for `luci-app-uniwrt-os`.
- A regression test covering applied Wi-Fi encryption and passphrase persistence.
- Future phases: traffic rules, client management, VPN panel, DPI, and controller mode.

## Safety model

The backend:

1. collects current state,
2. validates and compiles a plan,
3. previews the generated UCI commands,
4. backs up relevant UCI files,
5. commits network/config changes,
6. schedules a 60-second rollback timer,
7. reloads network, DNS, firewall, and optionally Wi-Fi.

The UI shows management-impact warnings and a pending confirmation state.

## Known risks / open validation

- Initial POC code is untracked and has not been committed.
- `confirm_apply` requires a non-empty matching token.
- Token persistence uses a shell fallback and apply reverts if rollback protection
  cannot be scheduled.
- Hardware coverage is `swconfig`-focused; DSA behavior is not implemented.
- Editing or moving the management LAN can disrupt SSH/LuCI access.
- A temporary WPA2 SSID was visible during live testing, but the workstation
  could not associate and hostapd logged `AP-STA-POSSIBLE-PSK-MISMATCH`.
- The app preview reported WPA2 (`psk2`), while a read-only UCI snapshot reported
  `encryption=none` with no key. After restoring the saved backup, runtime state
  reported `psk2`; the cause of this discrepancy is unknown.
- The compiler fixture suite checks generated Wi-Fi encryption mode but does
  not exercise `apply_plan()` or verify that the key persists to UCI.
- Firewall rules and preset semantics need positive/negative isolation testing.
- Port behavior needs testing on the `switch0` target before broad hardware use.
- Runtime `ucode` and real-router behavior remain separate from the new static QA
  coverage.
- Actual traffic isolation still needs positive and negative client traffic
  tests; the policy compiler has only had preview and reversible apply checks.

## Validation performed

- Repository and branch state inspected: `feat/uniwrt-os-networks`.
- Package file inventory inspected.
- Backend entry points and UI RPC calls inspected.
- Local JSON validation passed for both POC JSON files.
- Static package QA coverage was added for POC files, menu, backend method names,
  and RPC/ACL declarations.
- The equivalent local Python checks passed: both JSON files parse, all six UI RPC
  calls are ACL-granted, all six backend methods exist, and the menu view exists.
- The repository's `qa-static.sh` and JavaScript syntax checks were not run because
  Bash and Node.js are unavailable in this workspace.
- Eleven compiler fixture checks passed using the router's `ucode` runtime.
  The compiler module and test script were staged under `/tmp` only; no UCI
  changes were made by the tests.
- After installing the extracted compiler module and rpcd backend, `ucode -c`,
  `rpcd reload`, `ubus call uniwrt_os get_state`, and an empty
  `preview_network` validation request succeeded. The existing IoT VLAN 20
  configuration and `pending_confirm: false` were preserved.
- `qa-static.sh` now checks that the compiler module and test script exist and
  runs the fixture suite when `ucode` is installed.
- A temporary Guest test network (VLAN 30, subnet `192.168.30.1/24`, SSID
  `UniWRT-Test`) was applied without assigning a physical port. The SSID was
  visible, but a Windows client could not associate; the router logged a
  possible PSK mismatch. No DHCP, DNS, WAN, router-management, or isolation
  traffic tests were completed.
- The temporary test network and SSID were removed with the backend
  `delete_network` method and the change was confirmed. Final read-only state
  reports no `test_guest`, no `UniWRT-Test`, and `pending_confirm: false`.
  Existing IoT VLAN 20 remains at `192.168.20.1/24`, with LAN-to-IoT allowed
  and IoT-to-LAN blocked. The temporary Windows WLAN profile and XML file were
  also removed.
- Do not treat the WPA2/UCI discrepancy as a confirmed root cause; inspect the
  save RPC payload, compiler output, UCI commits, and wireless reload before
  repeating a client test. Do not expose or log the passphrase during diagnosis.
- Live custom-policy preview and reversible apply/rollback passed on a temporary
  VLAN without assigning a physical port or SSID. The generated plan included
  WAN and inter-network forwardings plus the requested router-service rules;
  rollback returned the router to its previous configuration.
- The router's current IoT VLAN 20 (`192.168.20.1/24`) and IoT SSID remain
  intact. Read-only state discovery reports Internet access, DHCP/DNS-only
  router access, no IoT-to-LAN access, and LAN-to-IoT access.
- Browser verification confirmed the stylesheet loads from its corrected URL,
  the directional matrix renders, and the existing IoT policy is populated
  correctly. The IoT edit was canceled without applying changes.
- Router `ucode -c` and `rpcd` reload passed after the WAN preset display fix.
- Router SSH connectivity and the `swconfig` baseline were verified.
- Live router validation passed:
  - `ucode -c` and `rpcd` reload succeeded.
  - `ubus call uniwrt_os get_state` discovered `switch0`, port 1 as LAN,
    port 0 as WAN, and radio0.
  - Preview of isolated VLAN 20 generated a valid plan for
    `192.168.20.1/24` with no management impact.
  - Save applied VLAN 20 UCI to `network`, `dhcp`, and `firewall`.
  - `swconfig dev switch0 vlan 20 get ports` reported `6t`.
  - The generated confirmation token was persisted and immediately confirmed.
  - Manual rollback returned success and removed the POC interface, DHCP,
    firewall zone, switch VLAN 20, and remained on LAN `192.168.1.1/24`.
- A second isolated VLAN test was intentionally left unconfirmed; automatic
  rollback cleared its token and removed the interface and switch VLAN after
  the 60-second timeout. LAN remained `192.168.1.1/24`.
- Live testing remains incomplete for Wi-Fi attachment, physical port assignment,
  DHCP client reachability, and cross-zone firewall behavior.
- The POC files remain installed on the router for continued UI testing; no test
  VLAN/config sections remain, and the normal LAN address is intact.

## Exact resume point

Before changing implementation:

1. Trace the save request from `networks.js` through `save_network`,
   `compile_plan()`, `apply_plan()`, and the wireless reload to explain why
   previewed WPA2 differed from the observed UCI snapshot.
2. Add a focused regression test for applied Wi-Fi encryption/key persistence,
   extracting a testable helper if needed without exposing secrets.
3. After the fix, repeat a temporary WPA2 SSID test with wired management
   available and a timed rollback. Verify the saved encryption mode without
   printing the passphrase before attempting client association.
4. With a client attached, test DHCP/DNS, WAN, router-management restrictions,
   and directional isolation. A second client is needed to test both LAN↔Guest
   traffic directions.
5. Run `qa-static.sh` and JavaScript syntax checks once Bash and Node.js are
   available; the POC package/ACL/menu Python checks already pass.
6. Update this checkpoint after each implementation change.

## Next intended milestone

Resolve and regression-test Wi-Fi encryption/key persistence first, then repeat
the reversible SSID test and continue with DHCP client connectivity and firewall
behavior on hardware. Do not begin DSA support or off-router control until those
`swconfig` cases pass.

## Documentation updates

- [unifi_openwrt_plan.md](../../unifi_openwrt_plan.md) now records the compiler
  regression suite as part of Phase 2.
- This checkpoint records the compiler module, fixture coverage, router runtime
  validation, and the next hardware-test constraints.
