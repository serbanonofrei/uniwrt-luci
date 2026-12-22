#!/usr/bin/env bash
set -euo pipefail

checker="${1:-tests/test-uniwrt-os-package.sh}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

package="$work/package.apk"
apk="$work/apk"
touch "$package"

cat > "$apk" <<'SH'
#!/usr/bin/env bash
set -euo pipefail

[[ "$1" == "--allow-untrusted" ]]
[[ "$2" == "extract" ]]
[[ "$3" == "--destination" ]]
root="$4"
[[ -f "$5" ]]

mkdir -p "$root/etc/config" "$root/usr/share/ucode/uniwrt_os" \
    "$root/usr/share/rpcd/ucode" "$root/usr/share/rpcd/acl.d" \
    "$root/usr/share/luci/menu.d" "$root/www/luci-static/resources/view/uniwrt-os" \
    "$root/www/luci-static/resources" "$root/www/luci-static/uniwrt-os"
for path in \
    etc/config/uniwrt_os \
    usr/share/ucode/uniwrt_os/compiler.uc \
    usr/share/rpcd/ucode/uniwrt_os \
    usr/share/rpcd/acl.d/luci-app-uniwrt-os.json \
    usr/share/luci/menu.d/luci-app-uniwrt-os.json \
    www/luci-static/resources/view/uniwrt-os/networks.js \
    www/luci-static/resources/uniwrt_os_wifiqr.js \
    www/luci-static/uniwrt-os/style.css; do
    : > "$root/$path"
done
printf "%s\n" "dhcpv4: plan.dhcp_enabled ? 'server' : 'disabled'" \
    > "$root/usr/share/ucode/uniwrt_os/compiler.uc"
SH
chmod +x "$apk"

APK_BIN="$apk" bash "$checker" "$package"
