# UniFi OS Features on OpenWrt: Comparison, Limitations & Draft Plan

> [!IMPORTANT]
> Implementation status and resumable agent checkpoints are maintained in
> [`docs/implementation-checkpoints/README.md`](docs/implementation-checkpoints/README.md).
> The current implementation checkpoint is
> [`001 — Unified Networks / VLAN POC`](docs/implementation-checkpoints/001-unified-networks-vlan-poc.md).

## 1. Core Architectural Difference: Why UniFi Feels Easier

UniFi OS and OpenWrt solve the same networking problems from opposite directions:

| Dimension | UniFi OS (UniFi Network) | Stock OpenWrt (+ UniWRT Theme) | Proposed "UniWRT Layer" |
| :--- | :--- | :--- | :--- |
| **Mental model** | **Intent-based**: user defines *Networks*, *Wi-Fi*, *Port Profiles*, *Traffic Rules* | **Subsystem-based**: user manually wires `network`, `switch_vlan`/DSA, `dhcp`, `firewall`, `wireless` | **Intent compiler** over UCI (`ucode` + `rpcd` + LuCI JS) |
| **Control plane** | Central controller (UniFi Console / Cloud Key) pushing unified JSON state | Local per-device UCI files + `ubus` + `procd` | Local `ucode` `rpcd` plugin on-device (optional off-router multi-node sync later) |
| **State sync** | Single source of truth in controller DB; overwrites device state | Direct UCI editing; no cross-file invariants enforced | High-level sections + deterministic UCI generation with rollback |
| **Current UniWRT state** | N/A | Visual theme (`header.ut`, `footer.ut`) + 3 views (`overview.js`, `netmap.js`, `settings.js`) | Extend into a true `luci-app-*` abstraction layer |

> [!NOTE]
> On `192.168.1.1`, `luci-theme-uniwrt` currently provides skinning and display views (`overview.js`, `netmap.js`, `settings.js` in `/www/luci-static/resources/view/uniwrt`), while all actual configuration still goes through standard LuCI (`luci-mod-network`, `luci-app-firewall`, `luci-mod-system`).

---

## 2. Router Baseline & Hard Constraints (`192.168.1.1`)

Any on-device layer must fit the hardware verified on this router:

- **Target / CPU**: `ramips/mt76x8` (`mipsel_24kc`) — single-core MIPS class
- **OS**: `OpenWrt SNAPSHOT r38641-c59fd6191a` (`fw4` / nftables, `ucode`-based LuCI, `rpcd`)
- **Storage**: `/overlay` has **`9.8 MB` total / `6.9 MB` free** (`/rom` is `4.0 MB`)
- **Memory**: **`121,752 KB` (~119 MiB) total RAM**, ~`55–68 MB` available, no swap
- **Switch**: `switch0 - rt305x` (`swconfig` with `vlan 1: 1 6t`, `vlan 2: 0 6t` — 2 physical ports + CPU port `6t`)
- **Wireless**: 1x 2.4 GHz `mac80211` radio (`radio0`), currently running both AP (`default_radio0`, disabled) and STA (`wwan`, connected)

### What this rules out on-device
- **No heavy runtimes**: Node.js, Python, Go microservices, Java/MongoDB (what real UniFi Network uses), or Docker cannot run here.
- **No heavy packet-inspection daemons**: Suricata/Snort IDS/IPS or full nDPI deep packet inspection will exhaust RAM and tank throughput on `mt76x8`.
- **Must use OpenWrt's native stack**: Client-side LuCI JS + `ucode` (`rpcd` plugin under `/usr/share/rpcd/ucode/`) + `uci` + `ubus`. A full feature layer written this way uses **~50–150 KB** of flash and **negligible extra RAM**.

---

## 3. Feature Comparison: UniFi OS vs OpenWrt

### A. Can Be Brought Cleanly (High Value, Native Fit)

| UniFi Feature | How UniFi Does It | OpenWrt Native Equivalents | Complexity |
| :--- | :--- | :--- | :--- |
| **Networks / VLANs Wizard** | Single form: Name, VLAN ID, Subnet, Isolation preset | Coordinated writes to `network` (`switch_vlan` / DSA `bridge-vlan` + `interface`), `dhcp` (`dhcp` pool), `firewall` (`zone` + `forwarding`/`rule`) | Medium |
| **Switch Port Profiles** | Click port → pick *Native Network* + *Tagged Networks* or *Disabled* | Abstracts `swconfig` (`config switch_vlan` port strings like `1t 6t`) or DSA (`bridge-vlan` ports) into human-readable port profiles | Medium |
| **Simplified Wi-Fi** | SSID + Passphrase + pick *Network* + toggles (*Client Isolation*, *Fast Roaming*, *Hide SSID*, *Schedule*) | `wireless` (`wifi-iface` `network`, `isolate`, `ieee80211r`, `hidden`, etc.) + QR code (`luci-lib-uqr` is already installed!) | Low–Medium |
| **Simple Traffic / Firewall Rules** | *"Block IoT to LAN"*, *"Allow Guest to Printer"*, *"Allow SSH/LuCI from VPN"* | `fw4` UCI `rule` / `forwarding` templates mapped to named networks instead of raw zones/chains | Low–Medium |
| **Port Forwarding Presets** | App-aware or simple External Port → Internal Client IP/Port | `firewall.@redirect` with client picker populated from DHCP leases (`ubus call luci-rpc getDHCPLeases`) | Low |
| **Client List & Management** | Friendly client names, online status, IP/MAC, static DHCP reservation, block client | Merge `iwinfo`/ARP/`dhcp.leases`/ZeroTier peers; one-click *Fixed IP* (`dhcp.@host`) and *Block* (`fw4` MAC drop rule) | Low–Medium |
| **VPN / ZeroTier One-Click** | Toggle VPN on/off, pick *"Access Router"*, *"Access LAN"*, *"Route All Traffic"* | Automates `zerotier` (new `config network` UCI format) / WireGuard + `fw4` zones & masquerading | Low |
| **Safe Config Apply** | Automatic provisioning check; reverts if unreachable | Built-in LuCI `uci.apply` / `rpcd` confirm-rollback (e.g. 60–90s timer before auto-revert) | Low |

### B. Partially Feasible (Works with Caveats)

| UniFi Feature | Limitation on OpenWrt / This Hardware | Practical Alternative |
| :--- | :--- | :--- |
| **Traffic Identification / DPI & App Blocking** | True L7 DPI requires heavy conntrack/nDPI/eBPF (`kmod-netifyd` or `banIP`/AdGuard) which strains `mt76x8` RAM & CPU | Lightweight **DNS-level filtering/visibility** (`dnsmasq` logging, `adblock-fast` / `banip` if flash allows) + per-IP byte counters via `nftables` |
| **Bandwidth / Speed Limits per Client or Network** | Needs `tc`/SQM (`luci-app-sqm` / `cake` or `nft-qos`); CPU-bound on `mt76x8` | Optional `sqm-scripts` / simple per-network or per-IP rate limits (`tc`) with clear CPU warning |
| **Topology / Network Map** | UniWRT already has `netmap.js`; without LLDP/UniFi discovery across switches, downstream wired switches are invisible | Enhance `netmap.js` using ARP + DHCP leases + `iwinfo` + ZeroTier peers + `lldpd` (optional) |
| **Guest Captive Portal** | UniFi has built-in hotspot portal + vouchers | Requires `nodogsplash` / `opennds` (~200–400 KB); doable as an optional module, not core |
| **Multi-WAN / Failover** | `mwan3` works well on OpenWrt, including `wwan` + `wan` | Optional wizard wrapping `mwan3` (only install if user needs dual-WAN failover) |

### C. Cannot Be Brought Directly (Fundamental Gaps)

| UniFi Feature | Why It Doesn't Translate 1:1 |
| :--- | :--- |
| **Zero-Touch Multi-Device Adoption (APs + Switches)** | UniFi uses proprietary L2/L3 inform protocol across identical UniFi hardware. OpenWrt devices are independent routers unless managed by an **off-router controller** (e.g., OpenWISP or a custom SSH/`ubus` manager). |
| **UniFi Teleport / Site Magic Mesh** | Proprietary Ubiquiti overlay. **Equivalent**: ZeroTier (already running) or WireGuard + Tailscale (though Tailscale binary is too large for 6.9 MB flash!). |
| **Real-time Threat Management (IPS/IDS)** | Suricata requires 512 MB–1 GB+ RAM; impossible on 121 MB RAM `mt76x8`. |
| **Hardware Switch Features (STP/RSTP per port, 802.1X RADIUS port auth, PoE power cycling)** | Depends on specific switch chip & driver (`rt305x` `swconfig` lacks PoE/802.1X). |
| **UniFi Protect / Access / Talk** | Separate hardware appliances/NVRs and proprietary ecosystems. |

---

## 4. Proposed Architecture: "UniWRT Intent Layer"

```mermaid
flowchart TD
    UI["LuCI JS Views (UniFi-style UI)<br/>Networks / Wi-Fi / Ports / Rules / Clients / VPN"]
    UBUS["ubus RPC (rpcd + ucode)<br/>/usr/share/rpcd/ucode/uniwrt_os"]
    META["Intent Metadata (/etc/config/uniwrt_os)<br/>Friendly names, presets, port profiles"]
    COMP["Compiler & Safety Engine<br/>swconfig OR DSA auto-detection + Rollback"]
    UCI["OpenWrt UCI Subsystems<br/>network | dhcp | firewall | wireless | zerotier"]

    UI -->|"ubus calls"| UBUS
    UBUS <--> META
    UBUS --> COMP
    COMP -->|"uci stage + commit + rollback"| UCI
```

### Key Design Principles
1. **No Lock-In / Coexists with Raw LuCI**:
   - Everything compiles down to clean, standard OpenWrt UCI configs (`network`, `dhcp`, `firewall`, `wireless`, `zerotier`).
   - Advanced users can still drop into SSH or standard LuCI at any time.
2. **Switch Driver Abstraction (`swconfig` + DSA)**:
   - Detect switch type automatically (`swconfig list` vs `/sys/class/net` DSA bridge ports).
   - On `mt76x8` (`rt305x`), handle `switch_vlan`, CPU port tagging (`6t`), and `eth0.<vid>` transparently so the user never sees `0t 1 6t`.
3. **Never Lock Out the Admin**:
   - Every network/port/firewall mutation runs behind a staged UCI apply + reachability check (auto-reverts in 60–90s if the browser cannot reach the router's `ubus` endpoint).
   - Protect management access on `lan` (and optionally `zerotier`) against accidental self-blocking rules.
4. **Preset-Driven Defaults**:
   - **Trusted Network**: DHCP enabled, internet access (`wan`), full inter-LAN routing.
   - **Guest Network**: DHCP enabled, internet access (`wan`), **blocked from LAN & router management** (only DHCP/DNS allowed to router), optional Wi-Fi client isolation.
   - **IoT Network**: DHCP enabled, internet access (`wan`), **blocked from initiating connections to LAN**, while **LAN → IoT** is allowed (so phones/Home Assistant can reach IoT devices).

---

## 5. Phased Implementation Plan

### Phase 1 — Backend Foundation (`rpcd` + `ucode`) & Safety Layer
- Create `/usr/share/rpcd/ucode/uniwrt_os` + ACL `/usr/share/rpcd/acl.d/luci-app-uniwrt-os.json` + menu `/usr/share/luci/menu.d/luci-app-uniwrt-os.json`.
- Implement hardware discovery (`swconfig` vs DSA, physical ports, radios, existing interfaces, ZeroTier state).
- Implement atomic UCI staging + rollback wrapper and `/etc/config/uniwrt_os` metadata schema.

### Phase 2 — Unified Networks & VLANs (Highest Impact)
- **Networks view**: List existing networks (`LAN`, `WAN`, plus user-created VLANs) with subnet, VLAN ID, isolation mode, and active client count.
- **Create / Edit / Delete Network wizard**:
  - Auto-picks next free VLAN ID & `192.168.<vid>.1/24` subnet.
  - Compiles `switch_vlan` + `interface` + `dhcp` + `firewall` zone/rules in one click.
  - Edit presets after creation, then control Internet, router-service, and directional access between listed local networks.
  - Safety guard: refuses deleting/breaking the active management network unless confirmed.
- Keep a fixture-driven ucode regression suite for swconfig parsing and plan compilation; tests use synthetic discovered state and do not commit UCI.

### Phase 3 — Visual Switch Port Profiles & Simplified Wi-Fi
- **Ports view**: Visual diagram of physical ports (`WAN`, `LAN 1`, etc.) with dropdowns for **Native Network** and **Tagged Networks** (compiles to `switch_vlan` on `switch0`).
- **Wi-Fi view**: Card per SSID showing QR code (`luci-lib-uqr`), password reveal/copy, **Network** dropdown (links to Phase 2 networks), and simple toggles (*Client Isolation*, *Hidden SSID*, *Fast Roaming*).

### Phase 4 — Simple Traffic Rules, Client Management & ZeroTier Panel
- **Clients view**: Unified table (hostname, IP, MAC, interface/network, signal/link), *Set Fixed IP*, *Block Internet / Block Device*.
- **Traffic Rules**: Human-readable rule builder (*Source Network/Client → Allow/Block → Destination Network/Client/Internet*).
- **ZeroTier / VPN view**: Shows Node ID (`f44f740868`), network status (`OK` / `ACCESS_DENIED`), assigned IP, and one-click toggles for **Router Access (SSH/LuCI)**, **LAN Access**, and **Exit Node**.

### Phase 5 — Packaging & Optional Multi-Device Scope
- Package cleanly as an `.ipk` / OpenWrt feed package (`luci-app-uniwrt-os`) so it survives sysupgrades and installs cleanly on other OpenWrt routers (including DSA targets).
- *(Optional future phase)*: If managing multiple OpenWrt APs/routers, build an off-router controller script/app that talks to each node's `uniwrt_os` `ubus` API over ZeroTier.

---

## 6. Confirmed Scope and Deferred Decisions

- Build a separate `luci-app-uniwrt-os` package alongside the UniWRT theme so
  theme-only and intent-layer builds can be compared independently.
- Start with an on-router LuCI app. Defer off-router multi-device control until
  the on-router POC is validated.
- Start hardware support on the current `swconfig` router. DSA support remains a
  future compatibility milestone.
- Make Unified Networks and VLANs the first feature area, including Wi-Fi
  attachment, tagged trunks, untagged access ports, editable isolation presets,
  and access between LAN/VLANs.
- Keep standard LuCI network/firewall menus available for comparison.
