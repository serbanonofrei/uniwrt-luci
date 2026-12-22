#!/usr/bin/env bash
# Run inside the release-specific OpenWrt SDK image.
set -euo pipefail
if [ -f setup.sh ]; then bash setup.sh; fi
sed -e 's,https://git.openwrt.org/feed/,https://github.com/openwrt/,' \
    -e 's,https://git.openwrt.org/project/,https://github.com/openwrt/,' \
    -e 's,https://git.openwrt.org/openwrt/,https://github.com/openwrt/,' \
    feeds.conf.default > feeds.conf
# Feed indexing and package preparation may write into the feed directory.
feed_dir="$(mktemp -d)"
FULL="${PACKAGE}-full"
packages=("$PACKAGE" "$FULL")
extra_packages=()
if [[ -n "${EXTRA_PACKAGES:-}" ]]; then
    read -r -a extra_packages <<< "$EXTRA_PACKAGES"
    packages+=("${extra_packages[@]}")
fi
for pkg in "${packages[@]}"; do
    cp -R "/feed/$pkg" "$feed_dir/"
done
cp "/feed/$PACKAGE/ucode/template/themes/uniwrt/version" "$feed_dir/$FULL/version"
test -s "$feed_dir/$FULL/htdocs/luci-static/uniwrt/geo/geo.bin.gz" || { echo "geo.bin.gz missing: run scripts/make-geo.py first" >&2; exit 1; }
echo "src-link $FEEDNAME $feed_dir" >> feeds.conf
./scripts/feeds update -a
./scripts/feeds install -p "$FEEDNAME" "${packages[@]}"
langs=(zh_Hans:zh-cn es:es)
langpkgs=()
for pkg in "${packages[@]}"; do
    printf 'CONFIG_PACKAGE_%s=m\n' "$pkg" >> .config
done
for l in "${langs[@]}"; do
    langpkgs+=("luci-i18n-uniwrt-${l#*:}")
    printf 'CONFIG_LUCI_LANG_%s=y\nCONFIG_PACKAGE_luci-i18n-uniwrt-%s=m\n' "${l%%:*}" "${l#*:}" >> .config
done
make defconfig
for pkg in "${packages[@]}" "${langpkgs[@]}"; do
    grep -Eq "^CONFIG_PACKAGE_${pkg}=[ym]$" .config
done
for pkg in "${packages[@]}"; do
    make -j"$(nproc)" "package/$pkg/compile" V=s
done
for pkg in "${packages[@]}" "${langpkgs[@]}"; do
    mapfile -t files < <(find bin/packages -type f -name "${pkg}[-_][0-9]*.$EXT")
    if [ "${#files[@]}" -ne 1 ]; then
        echo "Expected one $pkg .$EXT package, found ${#files[@]}" >&2
        exit 1
    fi
    asset=${files[0]##*/}
    if [[ " ${extra_packages[*]} " == *" $pkg "* ]]; then
        # Extra experimental packages are built per SDK release and must not
        # overwrite one another when artifacts are merged for publication.
        asset="${asset%.$EXT}_openwrt-${SDK_RELEASE}.$EXT"
    elif [[ " ${langpkgs[*]} " == *" $pkg "* && "$EXT" == ipk ]]; then
        # The two SDKs can assign the same PO version. Keep both release assets.
        asset="${asset%_all.ipk}_openwrt-${SDK_RELEASE}_all.ipk"
    fi
    cp "${files[0]}" "/out/$asset"
    if [[ " ${extra_packages[*]} " == *" $pkg "* ]]; then
        if [[ "$EXT" == apk ]]; then
            APK_BIN="$PWD/staging_dir/host/bin/apk" \
                bash /feed/tests/test-uniwrt-os-package.sh "/out/$asset"
        else
            bash /feed/tests/test-uniwrt-os-package.sh "/out/$asset"
        fi
    fi
done
