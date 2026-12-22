#!/usr/bin/env bash
set -euo pipefail

package="${1:?usage: $0 <luci-app-uniwrt-os.ipk|apk>}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

archive="$work/archive"
root="$work/root"
mkdir -p "$archive" "$root"
payload_extracted=0

if tar -tf "$package" >/dev/null 2>&1; then
    tar -xf "$package" -C "$archive"
elif ar t "$package" >/dev/null 2>&1; then
    (cd "$archive" && ar x "$package")
elif [[ "$package" == *.apk ]]; then
    apk_bin="${APK_BIN:-$(command -v apk || true)}"
    if [ -z "$apk_bin" ] || [ ! -x "$apk_bin" ]; then
        echo "error: OpenWrt apk tool is required to inspect $package" >&2
        exit 1
    fi
    "$apk_bin" --allow-untrusted extract --destination "$root" "$package"
    payload_extracted=1
else
    echo "error: unsupported package archive: $package" >&2
    exit 1
fi

if [ "$payload_extracted" -eq 0 ]; then
    if [ -f "$archive/data.tar.gz" ]; then
        tar -xzf "$archive/data.tar.gz" -C "$root"
    elif [ -f "$archive/data.tar" ]; then
        tar -xf "$archive/data.tar" -C "$root"
    else
        cp -R "$archive/." "$root/"
    fi
fi

for path in \
    etc/config/uniwrt_os \
    usr/share/ucode/uniwrt_os/compiler.uc \
    usr/share/rpcd/ucode/uniwrt_os \
    usr/share/rpcd/acl.d/luci-app-uniwrt-os.json \
    usr/share/luci/menu.d/luci-app-uniwrt-os.json \
    www/luci-static/resources/view/uniwrt-os/networks.js \
    www/luci-static/resources/uniwrt_os_wifiqr.js \
    www/luci-static/uniwrt-os/style.css; do
    if [ ! -f "$root/$path" ]; then
        echo "error: package is missing $path" >&2
        exit 1
    fi
done

if ! grep -Fq "dhcpv4: plan.dhcp_enabled ? 'server' : 'disabled'" \
    "$root/usr/share/ucode/uniwrt_os/compiler.uc"; then
    echo "error: packaged compiler is missing the DHCPv4 server-mode fix" >&2
    exit 1
fi

echo "UniWRT OS package payload verified: $(basename "$package")"
