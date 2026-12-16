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
packages=("$PACKAGE")
extra_packages=()
if [[ -n "${EXTRA_PACKAGES:-}" ]]; then
    read -r -a extra_packages <<< "$EXTRA_PACKAGES"
    packages+=("${extra_packages[@]}")
fi
for pkg in "${packages[@]}"; do
    cp -R "/feed/$pkg" "$feed_dir/"
done
echo "src-link $FEEDNAME $feed_dir" >> feeds.conf
./scripts/feeds update -a
./scripts/feeds install -p "$FEEDNAME" "${packages[@]}"
langpkg=luci-i18n-uniwrt-zh-cn
for pkg in "${packages[@]}"; do
    printf 'CONFIG_PACKAGE_%s=m\n' "$pkg" >> .config
done
printf 'CONFIG_LUCI_LANG_zh_Hans=y\nCONFIG_PACKAGE_%s=m\n' "$langpkg" >> .config
make defconfig
for pkg in "${packages[@]}" "$langpkg"; do
    grep -Eq "^CONFIG_PACKAGE_${pkg}=[ym]$" .config
done
# The language package is generated as a subpackage when its parent is built.
for pkg in "${packages[@]}"; do
    make -j"$(nproc)" "package/$pkg/compile" V=s
done
for pkg in "${packages[@]}" "$langpkg"; do
    mapfile -t files < <(find bin/packages -type f -name "${pkg}[-_]*.$EXT")
    if [ "${#files[@]}" -ne 1 ]; then
        echo "Expected one $pkg .$EXT package, found ${#files[@]}" >&2
        exit 1
    fi
    asset=${files[0]##*/}
    if [[ "$pkg" == "$langpkg" && "$EXT" == ipk ]]; then
        # The two SDKs can assign the same PO version. Keep both release assets.
        asset="${asset%_all.ipk}_openwrt-${SDK_RELEASE}_all.ipk"
    elif [[ " ${extra_packages[*]} " == *" $pkg "* ]]; then
        # Extra experimental packages are built per SDK release and must not
        # overwrite one another when artifacts are merged for publication.
        asset="${asset%.$EXT}_openwrt-${SDK_RELEASE}.$EXT"
    fi
    cp "${files[0]}" "/out/$asset"
    if [[ " ${extra_packages[*]} " == *" $pkg "* ]]; then
        bash /feed/tests/test-uniwrt-os-package.sh "/out/$asset"
    fi
done
