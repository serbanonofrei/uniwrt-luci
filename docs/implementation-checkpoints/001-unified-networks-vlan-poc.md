# 001 — Unified Networks / VLAN POC

**Status:** Initial implementation, editable inter-network policy controls, and
a fixture-driven compiler test harness are present. Core `swconfig` preview,
apply, confirmation, manual rollback, and timed rollback are verified on hardware.
A Wi-Fi-attached live test was attempted and cleaned up. Source review found and
fixed a blank-passphrase-on-edit security bug. The IoT DHCP omission is fixed in
the POC compiler and fixtures; the authorized source deployment and live DHCP
fix were verified with an Android client. Directional LAN/IoT checks confirmed
LAN-to-IoT forwarding and recorded an IoT-to-LAN connection refusal.

**Date:** 2026-12-16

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
- Supports hiding an SSID from normal scan lists; the UI states this is not a
  security feature, edit mode preserves the configured hidden state, and the
  networks list shows a Hidden SSID badge.
- Lets users reveal a passphrase they have entered in the Wi-Fi editor; stored
  passphrases remain undisclosed by state discovery. The entered value can also
  be copied when the browser permits clipboard access, with an explicit error
  when it does not.
- Generates an on-demand Wi-Fi QR code for open SSIDs or credentials entered
  in the editor. Existing secured SSIDs require the user to enter their key;
  the backend never returns a stored key to the UI.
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
- DHCP plan options explicitly enable `dhcpv4='server'` when DHCP is enabled,
  matching OpenWrt's current UCI format; disabled plans set DHCPv4 disabled.
- The static QA runner loads `uniwrt_os.compiler` from the package source root so
  fixtures exercise the checked-out module rather than an installed copy.
- Editing an existing AP with a blank passphrase now retains its configured
  encryption and key; entering a new passphrase replaces the key. The shared
  Wi-Fi UCI-option builder is tested for preserve, replace, and open-network
  behavior. An edit cannot target a Wi-Fi section attached to another network.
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
- Actual SDK build/release verification for `luci-app-uniwrt-os`; CI has not
  run against the local workflow changes yet.
- Hardware UI/apply verification of the hidden-SSID toggle and replacing the
  key on an existing secured SSID.
- QR display and credential copying for already-configured secured SSIDs without
  re-entering the passphrase.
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

- Initial POC implementation and compiler fixtures are committed in
  `28fdbe5`.
- `confirm_apply` requires a non-empty matching token.
- Token persistence uses a shell fallback and apply reverts if rollback protection
  cannot be scheduled.
- Hardware coverage is `swconfig`-focused; DSA behavior is not implemented.
- Editing or moving the management LAN can disrupt SSH/LuCI access.
- A temporary WPA2 SSID was visible during live testing, but the workstation
  could not associate and hostapd logged `AP-STA-POSSIBLE-PSK-MISMATCH`.
- Source review found that editing an existing SSID with an empty password
  compiled to `encryption=none` and deleted the stored key, despite the UI
  implying the existing security would be kept. The edit path now preserves
  the current encryption and omits the key update. The historical test was
  recorded as a create flow, so this bug alone does not conclusively explain
  that live discrepancy.
- Fixtures now test the UCI option builder used by `apply_plan()`, including
  key preservation and replacement. The blank-passphrase edit path has since
  been verified through an on-router save/reload. The create path with a
  supplied key has also been verified through save/reload; replacing the key
  on an existing secured SSID has not been hardware-tested.
- The new hidden-SSID UI setting and compiler path pass router-runtime fixtures,
  but have not yet been applied or visually checked on hardware. The passphrase
  visibility control also has not yet been visually checked.
- The passphrase visibility toggle affects only the typed editor value; it does
  not retrieve or reveal a stored wireless key. Clipboard copying likewise
  applies only to a newly entered passphrase. Browser clipboard permission and
  the UI feedback have not yet been visually tested on the router. The Wi-Fi
  QR preview has not yet been visually checked on hardware.
- The LAN-to-IoT forwarding rule and IoT-to-LAN rejection have been exercised
  with live clients. Other preset semantics and cross-zone combinations still
  need broader testing.
- Untagged access-port assignment has been verified for `switch0` Port 1.
  Tagged trunking and any other physical-port mappings remain untested.
- Runtime `ucode` and real-router behavior remain separate from the new static QA
  coverage.
- The live IoT DHCP failure was traced to the POC-created `dhcp.iot` section
  lacking `dhcpv4='server'`. OpenWrt's dnsmasq generator therefore emitted only
  the LAN range. With explicit authorization, the live router's
  `dhcp.iot.dhcpv4` was set to `server`, DHCP was committed, and dnsmasq
  restarted. The compiler and rpcd backend from `caa5a2a` have since been
  deployed and verified; request further router changes only with explicit
  authorization.
- Live directional testing now supplements the policy preview and reversible
  apply checks; details and the limits of the endpoint tests are recorded below.

## Validation performed

- Repository and branch state inspected: `feat/uniwrt-os-networks`.
- Package file inventory inspected.
- Backend entry points and UI RPC calls inspected.
- Local JSON validation passed for both POC JSON files.
- Static package QA coverage was added for POC files, menu, backend method names,
  and RPC/ACL declarations.
- The equivalent local Python checks passed: both JSON files parse, all six UI RPC
  calls are ACL-granted, all six backend methods exist, and the menu view exists.
- The full `qa-static.sh` suite passed using Git Bash, the installed Python
  runtime, and a temporary Node.js 22.17.1 runtime whose archive checksum was
  verified against the official Node.js checksum list. This covered JavaScript
  syntax, sidebar behavior, JSON/YAML, package/ACL/menu coverage, and existing
  theme regression checks. It was rerun after adding the passphrase visibility,
  entered-passphrase copy, and Wi-Fi QR controls; the QR payload unit test
  passed. The synthetic package payload test passed for both a complete package
  and a package missing the QR helper. The temporary Node.js files were removed
  afterward.
- Seventeen compiler fixture checks passed using the router's `ucode` runtime.
  The current compiler module and test script were staged under a temporary
  module path only; the tests did not modify UCI.
- The updated rpcd backend passed `ucode -c`; local JSON, RPC ACL/backend
  coverage, and `git diff --check` passed.
- After deployment and `/etc/init.d/rpcd reload`, read-only preview of an IoT
  edit with a blank passphrase returned a valid `psk2` plan, marked the key for
  preservation, and displayed the keep-key action. No UCI change was made.
- A new temporary SSID apply was blocked before execution by the environment's
  permission gate. Read-only verification afterward found no pending rollback
  or temporary network/SSID; the existing IoT VLAN 20 remained `psk2` with its
  key present.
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
- The blank-passphrase edit defect is fixed and its backend save/reload path is
  now verified. The historical mismatch was recorded as a create flow and may
  have had a different cause; browser-driven UI verification remains pending.
  Do not expose or log the passphrase during diagnosis.
- Read-only SSH checks confirmed `network.interface.iot` is up on `br-iot`
  (`192.168.20.1/24`), the AP is a bridge member, and DHCP/firewall UCI sections
  exist. `dhcp.lan` has `dhcpv4='server'`, while `dhcp.iot` did not; the active
  dnsmasq configuration consequently had only the LAN range, and logs reported
  no range for `br-iot`. No router UCI changes were made during this diagnosis.
- After adding explicit DHCPv4 mode to the POC plan, all 19 compiler fixtures
  passed on the router's `ucode` runtime and the updated rpcd backend passed
  `ucode -c`. Validation sources were staged in a unique `/tmp` directory and
  removed afterward; no UCI or service changes were made during fixture
  validation.
- After separate explicit authorization, SSH set and committed only
  `dhcp.iot.dhcpv4='server'` and restarted dnsmasq. The active config now has
  `192.168.20.100–192.168.20.249`; dnsmasq is running. Android connected to the
  existing IoT SSID and received `192.168.20.216`; DHCPDISCOVER/OFFER/REQUEST/ACK
  were confirmed in logs with MAC addresses redacted. While staying on IoT, the
  Android client opened a website and could not reach LuCI at `192.168.20.1`,
  matching the DHCP/DNS-only router-service policy.
- After separate authorization, deployed the compiler module and rpcd backend
  from `caa5a2a`; staged ucode fixtures and backend compilation passed before
  replacement. `rpcd` reload, backend `ucode -c`, and `ubus call uniwrt_os
  get_state` passed afterward, and installed hashes matched the commit. The
  DHCP config remained unchanged. Backups of the replaced files remain at
  `/tmp/uniwrt_os_deploy_caa5a2a_c85abbd8cf7e4552b191b1af90003b7d/backup/`.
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
- Live testing remains incomplete for physical port assignment and broader
  cross-zone preset combinations.
- The POC files remain installed on the router for continued UI testing; no test
  VLAN/config sections remain, and the normal LAN address is intact.
- Directional client checks were run with the S23 on IoT and the ThinkPad on
  LAN. The ThinkPad's other Wi-Fi connection initially routed probes away from
  OpenWrt; after Wi-Fi was turned off, Windows selected Ethernet via
  `192.168.1.1`. A TCP probe to `192.168.20.216:65000` timed out because no
  service was listening, while the fw4 `accept_to_iot` counter increased by
  four packets / 208 bytes, confirming LAN-to-IoT forwarding of the probe.
- For the reverse direction, a temporary HTTP listener bound only to
  `192.168.1.140:8765` served an empty directory. The S23's browser reported
  `ERR_CONNECTION_REFUSED`, and the listener logged no request, consistent with
  the IoT-to-LAN reject policy. The listener was stopped and its empty
  directory removed. No router configuration or persistent Windows route was
  changed during these checks.
- With explicit authorization, saved the existing IoT network through
  `save_network` with its passphrase blank. The preview selected `psk2` and
  `preserve_key=true`. The SSH session reset during reload; follow-up checks
  found no pending confirmation or UCI changes, the wireless config byte-for-
  byte matched the immediate pre-test backup, the key remained present, and
  the AP was active as `IoT` with WPA-PSK/CCMP while the IoT interface remained
  up at `192.168.20.1/24`. The key value was never displayed. The immediate
  post-reload check found no associated client; the S23 later reconnected at
  `192.168.20.216` with a strong AP signal.
- After explicit authorization, attempted the temporary secured-SSID
  create/supplied-key test. Three early attempts had incomplete verification
  and were left unconfirmed; correcting the Windows SSH wrapper to send raw
  UTF-8/LF input made the read-only post-reload checks reliable. A subsequent
  valid preview created the temporary Guest network on VLAN 30
  (`192.168.30.1/24`, CPU-only `6t`). The generated key matched the stored
  UCI key in memory without being displayed; the AP was active with
  WPA-PSK/CCMP and the test interface was up. The apply was confirmed only
  after those checks, then `delete_network` removed the test network. Final
  checks found no test interface, SSID, or VLAN 30, no pending confirmation or
  UCI changes, and IoT VLAN 20 remained up with its AP active and one client.
  No client traffic, DHCP, or Internet test was run on the temporary SSID.
- The Networks Wi-Fi editor now exposes the OpenWrt `hidden` option, defaults
  it off for new SSIDs, and retains the discovered state when editing. Compiler
  fixtures cover visible and hidden SSID plans. All 21 compiler fixtures passed
  on the router's `ucode` runtime using temporary source files; those files
  were removed, and no router UCI changes or service reloads occurred. The new
  UI toggle has not yet been applied or visually checked on hardware.
- With explicit authorization, temporarily assigned the active `switch0`
  Port 1 untagged to Guest VLAN 30 (`192.168.30.1/24`) while keeping CPU port 6
  tagged. The wired Windows client obtained a DHCP lease on VLAN 30, confirming
  access-port membership and DHCP. The apply was deliberately left unconfirmed;
  the 60-second rollback restored Port 1 to LAN/PVID 1. The Ethernet lease was
  renewed back on LAN, and final checks found no `porttest` interface, VLAN 30,
  pending confirmation, or UCI changes; IoT remained up. Internet and
  cross-zone traffic from the temporary wired Guest client were not tested.
- The SDK/release workflow now includes `luci-app-uniwrt-os` as a separate,
  release-specific package asset for OpenWrt 23.05, 24.10, and 25.12. A package
  payload check verifies the installed UI/backend/config files and the
  DHCPv4-server helper before the app asset is accepted. Static QA now requires
  the payload test and validates its shell syntax. The package is not included
  in the theme's standalone archive. Shell syntax, workflow YAML, and the
  payload check against synthetic `.ipk`/`.apk` archive layouts passed locally.
  The first PR run passed static QA but found that the SDK script attempted to
  compile `luci-i18n-uniwrt-zh-cn` as a standalone target. That language package
  is generated while compiling its parent theme; the script now compiles only
  package targets and collects generated language assets. After syncing the
  newer theme workflow, the SDK script also builds the standard and full theme
  packages alongside the Networks/VLAN app, while preserving release-specific
  app assets and payload checks. SDK reruns are pending. Docker and the SDK are
  unavailable in this workstation. After the sync, shell syntax, workflow YAML,
  package JSON, and whitespace checks passed locally. The complete static QA
  script could not run because Git Bash cannot locate Node or `python3`; rerun
  those checks in CI. The latest CI run passed the 23.05 and 24.10 SDK jobs, but
  the 25.12 build exposed that OpenWrt APK packages need the SDK's `apk extract`
  command for payload validation. The first fix used `apk extract` but it
  rejected the unsigned CI artifact; payload validation now passes
  `--allow-untrusted` to extraction only, and a focused mock-APK test checks
  this argument and required payload files. This does not bypass signature
  checks during package installation. The mock extraction test and shell
  syntax checks pass locally. CI on the latest commit passes static QA and all
  three SDK package builds, including the 25.12 APK extraction. Its follow-up
  install test failed because the test setup fetched apk-tools from a stale
  GitHub mirror rather than OpenWrt's pinned Alpine GitLab source; that fetch
  URL is corrected and the integration rerun is pending. The router reports
  OpenWrt SNAPSHOT at revision `c59fd6191a` and LuCI master at `688b22f`. The
  25.12 release artifact is not assumed compatible; establish matching SDK/feed
  compatibility before installing.
- Read-only WAN/DNS checks found the physical `wan` interface down and the
  wireless `wwan` uplink active on `phy0-sta0` (`10.117.123.92`). The router
  resolved `openwrt.org`, pinged `1.1.1.1`, and fetched the HTTP page. A wired
  LAN client resolved `openwrt.org` via `192.168.1.1`; its HTTPS request
  returned HTTP 200 from source `192.168.1.140`. During a separate wired HTTP
  GET, the fw4 `accept_to_wan` counter increased by one packet / 52 bytes,
  confirming LAN-to-uplink forwarding through the WAN zone. The router's own
  HTTPS `wget` timed out/reset, so router-originated HTTPS was not validated.
  No UCI changes or pending confirmation existed.

## Exact resume point

Next validation steps:

1. Verify the CI rerun, especially the standalone install tests using the
   correct pinned apk-tools source. Static QA and all three SDK package builds,
   including APK payload extraction, passed on the previous run.
2. Confirm package/dependency compatibility with the router's OpenWrt
   `c59fd6191a` and LuCI `688b22f` revisions. Do not install the stable 25.12
   artifact onto SNAPSHOT by assumption.
3. Validate tagged trunking or additional `switch0` port mappings only when a
   VLAN-aware test client/switch is available.
4. Test Guest-client Internet and cross-zone policy behavior when a Guest
   client path is available; test physical WAN separately when link is up.
5. Update this checkpoint after each implementation change or meaningful
   validation milestone.

## Next intended milestone

The live IoT DHCP pool is fixed; the updated helper is installed, and Android
DHCP, Internet access, router-management blocking, directional LAN/IoT
forwarding checks, blank-passphrase Wi-Fi edit persistence, and secured-SSID
create/supplied-key persistence passed. The temporary SSID/VLAN was removed,
and IoT remains intact. Untagged access assignment on Port 1 also passed and
was rolled back; tagged trunking remains untested. The SDK/release workflow now
builds the POC app as a separate package asset and checks the packaged DHCPv4
helper. PR static QA passed; initial SDK builds exposed and prompted a fix for
the generated language-package target, and the rerun is pending. LAN-to-uplink
forwarding and DNS are verified over the active wireless uplink; physical WAN
and Guest traffic remain open. Next, validate SDK builds and continue
Guest/cross-zone tests. Do not begin DSA support or off-router control until
those `swconfig` cases pass.

## Documentation updates

- [unifi_openwrt_plan.md](../../unifi_openwrt_plan.md) now records the compiler
  regression suite as part of Phase 2.
- This checkpoint records the compiler module, fixture coverage, router runtime
  validation, the Wi-Fi passphrase edit fix, and the next hardware-test
  constraints.
