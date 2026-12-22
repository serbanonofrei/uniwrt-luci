#!/usr/bin/env bash
#
# Static QA for UniWRT packages. Runs in CI (and locally) with no network
# and no OpenWrt SDK. Fails fast on any regression.
#
set -uo pipefail

PKG_DIR="luci-theme-uniwrt"
OS_PKG_DIR="luci-app-uniwrt-os"
fail=0
note() { printf '  %s\n' "$*"; }
ok()   { printf '\033[32mok\033[0m   %s\n' "$*"; }
bad()  { printf '\033[31mFAIL\033[0m %s\n' "$*"; fail=1; }

NODE="$(command -v node || command -v nodejs || true)"

echo "== JavaScript syntax (node --check) =="
if [ -n "$NODE" ]; then
  while IFS= read -r f; do
    if "$NODE" --check "$f" 2>/tmp/nodeerr; then ok "$f"; else bad "$f"; cat /tmp/nodeerr; fi
  done < <(find "$PKG_DIR" "$OS_PKG_DIR" -name '*.js' | sort)
else
  bad "node/nodejs not found"
fi

echo "== Sidebar behaviour =="
if [ -n "$NODE" ] && "$NODE" tests/test-sidebar.js; then
  ok "sidebar accordion and modifier clicks"
else
  bad "sidebar behaviour (see above)"
fi
if [ -n "$NODE" ] && "$NODE" tests/test-uniwrt-os-wifi-qr.js; then
  ok "Wi-Fi QR payload encoding"
else
  bad "Wi-Fi QR payload encoding (see above)"
fi

echo "== JSON validity =="
while IFS= read -r f; do
  if python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$f" 2>/tmp/jsonerr; then ok "$f"; else bad "$f"; cat /tmp/jsonerr; fi
done < <(find "$PKG_DIR" "$OS_PKG_DIR" -name '*.json' | sort)

echo "== Workflow YAML validity =="
for f in .github/workflows/*.yml; do
  [ -e "$f" ] || continue
  if python3 -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" "$f" 2>/tmp/yamlerr; then ok "$f"; else bad "$f"; cat /tmp/yamlerr; fi
done

echo "== ucode template tag balance =="
for f in "$PKG_DIR"/ucode/template/themes/uniwrt/*.ut; do
  a=$(grep -o '{%' "$f" | wc -l); b=$(grep -o '%}' "$f" | wc -l)
  c=$(grep -o '{{' "$f" | wc -l); d=$(grep -o '}}' "$f" | wc -l)
  e=$(grep -o '{#' "$f" | wc -l); g=$(grep -o '#}' "$f" | wc -l)
  if [ "$a" = "$b" ] && [ "$c" = "$d" ] && [ "$e" = "$g" ]; then
    ok "$(basename "$f")  ({%=$a {{=$c {#=$e)"
  else
    bad "$(basename "$f")  unbalanced: {%=$a %}=$b  {{=$c }}=$d  {#=$e #}=$g"
  fi
done

echo "== CSS brace balance =="
for f in "$PKG_DIR"/htdocs/luci-static/uniwrt/css/*.css "$OS_PKG_DIR"/htdocs/luci-static/uniwrt-os/*.css; do
  o=$(grep -o '{' "$f" | wc -l); c=$(grep -o '}' "$f" | wc -l)
  if [ "$o" = "$c" ]; then ok "$(basename "$f")  ($o pairs)"; else bad "$(basename "$f")  {=$o }=$c"; fi
done

echo "== Version is apk-valid (major.minor.fixup) =="
VER="$(tr -d '[:space:]' < "$PKG_DIR/ucode/template/themes/uniwrt/version")"
if printf '%s' "$VER" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then ok "version $VER"; else bad "version '$VER' is not apk-valid"; fi

echo "== No proprietary trademark strings in shipped files =="
if grep -rinE 'unifi|ubiquiti|ubnt' "$PKG_DIR" >/tmp/tm 2>/dev/null; then bad "trademark strings found:"; cat /tmp/tm; else ok "clean"; fi

echo "== Security: login form must not reflect the request URL (issue #2) =="
if grep -nE 'getenv\(.REQUEST_URI.\)|QUERY_STRING' "$PKG_DIR"/ucode/template/themes/uniwrt/*.ut >/tmp/refl; then
  bad "request data reflected into a template:"; cat /tmp/refl
else ok "no request reflection"; fi
if grep -nE '<form[^>]*\baction=' "$PKG_DIR/ucode/template/themes/uniwrt/sysauth.ut" >/tmp/act; then
  bad "login form has an action attribute (must post back to itself):"; cat /tmp/act
else ok "login form posts back to itself"; fi

echo "== Security: UCI values are validated before reaching <style>/<script> =="
for f in header.ut sysauth.ut; do
  if grep -q 'u_hex' "$PKG_DIR/ucode/template/themes/uniwrt/$f"; then ok "$f validates colours"; else bad "$f writes UCI values unvalidated"; fi
done

echo "== No legacy (pre-v2.0.15) files in the package =="
legacy=0
for p in "$PKG_DIR/luasrc" "$PKG_DIR/htdocs/luci-static/uniwrt/js" \
         "$PKG_DIR/htdocs/luci-static/uniwrt/css/uniwrt.css"; do
  [ -e "$p" ] && { bad "legacy path present: $p"; legacy=1; }
done
for f in "$PKG_DIR"/htdocs/luci-static/uniwrt/*.css "$PKG_DIR"/htdocs/luci-static/uniwrt/*.svg; do
  [ -e "$f" ] && { bad "stray asset outside css/ or img/: $f"; legacy=1; }
done
[ "$legacy" = 0 ] && ok "clean"

echo "== Shell scripts (busybox ash syntax) =="
SH="$(command -v busybox >/dev/null && echo 'busybox sh' || echo sh)"
for f in uniwrt-apply.sh scripts/make-standalone.sh "$PKG_DIR"/root/etc/uci-defaults/*; do
  if $SH -n "$f" 2>/tmp/sherr; then ok "$f"; else bad "$f"; cat /tmp/sherr; fi
done

if bash -n scripts/build-sdk.sh; then ok "scripts/build-sdk.sh"; else bad "scripts/build-sdk.sh"; fi
if bash -n tests/test-uniwrt-os-package.sh; then ok "tests/test-uniwrt-os-package.sh"; else bad "tests/test-uniwrt-os-package.sh"; fi
if bash -n tests/test-uniwrt-os-package-apk.sh; then ok "tests/test-uniwrt-os-package-apk.sh"; else bad "tests/test-uniwrt-os-package-apk.sh"; fi

echo "== LuCI widget mechanics the theme must provide =="
CSS="$PKG_DIR/htdocs/luci-static/uniwrt/css/cascade.css"
need() { # description, fixed string that must appear in cascade.css
  if grep -qF -- "$2" "$CSS"; then ok "$1"; else bad "$1 — missing: $2"; fi
}
need "closed dropdown shows only its selection"      '.cbi-dropdown > ul > li[display] { display: flex; }'
need "dropdown items hidden by default"              '.cbi-dropdown > ul > li {'
need "open dropdown list floats"                     '.cbi-dropdown[open] > ul.dropdown {'
need "multi-select checkboxes only while open"       '.cbi-dropdown[multiple][open] > ul.dropdown > li > form'
need "dropdown preview copy handled"                 '.cbi-dropdown[open] > ul.preview'
need "list entries have a removable × (::after)"     '.cbi-dynlist > .item::after'
need "shared tooltip popup can become visible"       'body > .cbi-tooltip {'
if grep -qE '\.cbi-dropdown ul\.dropdown li\.selected' "$CSS"; then
  bad "dropdown uses .selected class (LuCI sets a [selected] attribute)"
else ok "dropdown selection uses LuCI's [selected] attribute"; fi
if grep -nE '<script[^>]+luci\.js' "$PKG_DIR"/ucode/template/themes/uniwrt/footer.ut >/tmp/ljs; then
  bad "footer loads luci.js again (luci-base's header already does):"; cat /tmp/ljs
else ok "luci.js loaded once (by luci-base)"; fi

echo "== UniWRT OS POC package coverage =="
if python3 - "$OS_PKG_DIR" <<'PY'
import json
import pathlib
import re
import sys

pkg = pathlib.Path(sys.argv[1])
bad = 0

required = [
    pkg / "Makefile",
    pkg / "root/etc/config/uniwrt_os",
    pkg / "root/usr/share/luci/menu.d/luci-app-uniwrt-os.json",
    pkg / "root/usr/share/rpcd/acl.d/luci-app-uniwrt-os.json",
    pkg / "root/usr/share/rpcd/ucode/uniwrt_os",
    pkg / "root/usr/share/ucode/uniwrt_os/compiler.uc",
    pkg / "htdocs/luci-static/resources/view/uniwrt-os/networks.js",
    pkg / "htdocs/luci-static/resources/uniwrt_os_wifiqr.js",
    pkg / "htdocs/luci-static/uniwrt-os/style.css",
    pathlib.Path("tests/test-uniwrt-os-compiler.uc"),
    pathlib.Path("tests/test-uniwrt-os-package.sh"),
    pathlib.Path("tests/test-uniwrt-os-package-apk.sh"),
    pathlib.Path("tests/test-uniwrt-os-wifi-qr.js"),
]
for path in required:
    if not path.is_file():
        print("  missing required POC file:", path)
        bad = 1

menu = json.load(open(pkg / "root/usr/share/luci/menu.d/luci-app-uniwrt-os.json"))
for path, entry in menu.items():
    action = entry.get("action", {})
    if action.get("type") == "view":
        view = pkg / "htdocs/luci-static/resources/view" / (action["path"] + ".js")
        if not view.is_file():
            print("  menu", path, "-> missing view", view)
            bad = 1

acl = json.load(open(pkg / "root/usr/share/rpcd/acl.d/luci-app-uniwrt-os.json"))["luci-app-uniwrt-os"]
granted = set()
for section in ("read", "write"):
    for obj, methods in acl.get(section, {}).get("ubus", {}).items():
        granted.update((obj, method) for method in methods)

js = pkg / "htdocs/luci-static/resources/view/uniwrt-os/networks.js"
js_source = js.read_text()
for obj, method in re.findall(r"rpc\.declare\(\{\s*object:\s*'([^']+)',\s*method:\s*'([^']+)'", js_source):
    if (obj, method) not in granted:
        print("  networks.js calls ungranted ubus", obj + "." + method)
        bad = 1

backend = (pkg / "root/usr/share/rpcd/ucode/uniwrt_os").read_text()
compiler = (pkg / "root/usr/share/ucode/uniwrt_os/compiler.uc").read_text()
for method in ("get_state", "preview_network", "save_network", "delete_network", "confirm_apply", "rollback_apply"):
    if re.search(r"(?m)^\s*" + re.escape(method) + r":\s*\{", backend) is None:
        print("  missing backend method:", method)
        bad = 1

if js_source.count("'policy'") < 2:
    print("  preview/save RPC declarations do not both accept a policy object")
    bad = 1
for field in ("internet", "router_access", "allow_to", "allow_from"):
    if field not in js_source or field not in backend:
        print("  missing network access policy field:", field)
        bad = 1
if ("hidden: !!hiddenCheck.checked" not in js_source or
        "if (w.hidden)" not in js_source or
        "hidden: s.hidden == '1'" not in backend or
        "hidden: w.hidden" not in compiler):
    print("  hidden-SSID setting is not wired through UI, state discovery and compiler")
    bad = 1
if ("Show entered passphrase" not in js_source or
        "pskInput.type = pskShowCheck.checked ? 'text' : 'password'" not in js_source):
    print("  passphrase visibility toggle is missing from the Wi-Fi editor")
    bad = 1
if ("Copy entered passphrase" not in js_source or
        "pskCopyButton.disabled = !pskInput.value" not in js_source or
        "navigator.clipboard.writeText(pskInput.value)" not in js_source or
        "Clipboard access is unavailable" not in js_source):
    print("  entered-passphrase clipboard control is missing or incomplete")
    bad = 1
if ("'require uqr'" not in js_source or
        "'require uniwrt_os_wifiqr'" not in js_source or
        "Show Wi-Fi QR code" not in js_source or
        "+luci-lib-uqr" not in (pkg / "Makefile").read_text() or
        "needsNewKey && !pskInput.value" not in js_source or
        "saved keys are not exposed" not in js_source):
    print("  Wi-Fi QR feature or its lightweight LuCI dependency is missing")
    bad = 1

sys.exit(bad)
PY
then ok "POC files, menu, backend methods and ACL coverage"; else bad "POC package coverage (see above)"; fi

echo "== UniWRT OS APK payload extraction =="
if bash tests/test-uniwrt-os-package-apk.sh; then
  ok "APK payload checker allows unsigned build artifacts and validates contents"
else
  bad "APK payload checker"
fi

echo "== UniWRT OS compiler tests (ucode) =="
if command -v ucode >/dev/null 2>&1; then
  if ucode -L "$OS_PKG_DIR/root/usr/share/ucode" tests/test-uniwrt-os-compiler.uc; then
    ok "swconfig and network-plan compiler fixtures"
  else
    bad "UniWRT OS compiler tests"
  fi
else
  note "ucode not found; run tests/test-uniwrt-os-compiler.uc on an OpenWrt router"
fi

echo "== Views, ACL coverage and router load =="
# every menu entry points at a view that ships, and every ubus call our views
# make is granted by our ACL (a missing grant = a silently empty page on routers)
if python3 - "$PKG_DIR" <<'PY'
import json, re, sys, pathlib
pkg = pathlib.Path(sys.argv[1]); res = pkg / 'htdocs/luci-static/resources'; bad = 0
menu = json.load(open(pkg / 'root/usr/share/luci/menu.d/luci-theme-uniwrt.json'))
for path, e in menu.items():
    a = e.get('action', {})
    if a.get('type') == 'view' and not (res / 'view' / (a['path'] + '.js')).is_file():
        print('  menu %s -> missing view %s.js' % (path, a['path'])); bad = 1
    if a.get('type') == 'template' and not (pkg / 'ucode/template' / (a['path'] + '.ut')).is_file():
        print('  menu %s -> missing template %s.ut' % (path, a['path'])); bad = 1
acl = json.load(open(pkg / 'root/usr/share/rpcd/acl.d/luci-theme-uniwrt.json'))['luci-theme-uniwrt']
granted = {(o, m) for part in ('read', 'write') for o, ms in acl.get(part, {}).get('ubus', {}).items() for m in ms}
base = {('uci', m) for m in ('get', 'changes')} | {('session', 'access')}
for js in sorted((res / 'view/uniwrt').glob('*.js')) + [res / 'status-uniwrt.js']:
    for o, m in re.findall(r"rpc\.declare\(\{\s*object:\s*'([^']+)',\s*method:\s*'([^']+)'", js.read_text()):
        if (o, m) not in granted | base:
            print('  %s calls ubus %s.%s but the ACL does not grant it' % (js.name, o, m)); bad = 1
sys.exit(bad)
PY
then ok "menu views exist and every ubus call is granted by the ACL"; else bad "menu/ACL coverage (see above)"; fi
for f in "$PKG_DIR"/htdocs/luci-static/resources/status-uniwrt.js \
         "$PKG_DIR"/htdocs/luci-static/resources/view/uniwrt/overview.js \
         "$PKG_DIR"/htdocs/luci-static/resources/view/uniwrt/netmap.js; do
  if grep -q 'document\.hidden' "$f"; then ok "$(basename "$f") stops polling in background tabs"
  else bad "$(basename "$f") polls even while the browser tab is hidden"; fi
done
if grep -qE 'setInterval\(' "$PKG_DIR"/htdocs/luci-static/resources/view/uniwrt/netmap.js; then
  bad "netmap.js uses setInterval (must use LuCI's batched poll loop)"
else ok "netmap.js polls through LuCI's batched poll loop"; fi

echo "== Regression guards (v2.0.44 audit) =="
T="$PKG_DIR/ucode/template/themes/uniwrt"
if grep -nE "<link[^>]+cascade\.css\"" "$T/sysauth.ut" "$T/header.ut" >/tmp/cb; then bad "stylesheet without ?v= cache-buster:"; cat /tmp/cb
else ok "every page loads a versioned stylesheet"; fi
if grep -nE "'\{\{ *_\(" "$T"/*.ut >/tmp/tq; then bad "translation inside a quoted JS string (use sprintf('%J', ...)):"; cat /tmp/tq
else ok "translations in scripts are JSON-encoded"; fi
grep -q 'plainClick' "$PKG_DIR/htdocs/luci-static/resources/menu-uniwrt.js" \
  && ok "menu leaves Ctrl/Cmd/middle clicks to the browser" || bad "menu intercepts modifier clicks"
grep -qF '/^cleanx(-|$)/.test(c.name)' "$PKG_DIR/htdocs/luci-static/resources/menu-uniwrt.js" \
  && ok "CleanX's own menu entries are hidden when both themes are installed" || bad "CleanX's Network Map / settings entries would show under UniWRT"
grep -q "'pageshow'" "$T/footer.ut" && ok "Back/Forward restore clears the navigation fade" || bad "no pageshow handler for page-leaving"
OV="$PKG_DIR/htdocs/luci-static/resources/view/uniwrt/overview.js"
grep -q '1024 \* fs.total' "$OV" && ok "Overview scales procd KiB storage figures" || bad "Overview storage treats KiB as bytes"
grep -q 'info.unixtime' "$OV" && ok "Overview clock uses unixtime" || bad "Overview clock uses offset localtime"

[ -x "$PKG_DIR/root/usr/libexec/uniwrt-discover" ] && sh -n "$PKG_DIR/root/usr/libexec/uniwrt-discover" \
  && ok "IP-discovery helper is executable and parses" || bad "uniwrt-discover missing, not executable or broken"
grep -q "request_path) == 'admin/system/package-manager'" "$PKG_DIR/ucode/template/themes/uniwrt/footer.ut" \
  && ok "Upgrade-all script loads only on System -> Software" || bad "pkgall-uniwrt loaded outside the Software page"

echo "== Theme menu isolation =="
if [ -n "$NODE" ] && "$NODE" tests/test-theme-menu.js; then
  ok "theme menu isolation, ACL state and titles"
else
  bad "theme menu isolation (see above)"
fi

echo "== Required files present =="
for req in \
  "$PKG_DIR/Makefile" \
  "$PKG_DIR/ucode/template/themes/uniwrt/header.ut" \
  "$PKG_DIR/ucode/template/themes/uniwrt/footer.ut" \
  "$PKG_DIR/ucode/template/themes/uniwrt/sysauth.ut" \
  "$PKG_DIR/root/etc/uci-defaults/30_luci-theme-uniwrt" \
  "$PKG_DIR/root/usr/share/rpcd/acl.d/luci-theme-uniwrt.json" \
  "$PKG_DIR/root/usr/share/luci/menu.d/luci-theme-uniwrt.json"; do
  [ -f "$req" ] && ok "$req" || bad "missing $req"
done

echo
if [ "$fail" = 0 ]; then echo "ALL STATIC QA CHECKS PASSED"; else echo "STATIC QA FAILED"; fi
exit "$fail"
