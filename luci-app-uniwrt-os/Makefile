#
# Copyright (C) 2026 serbanonofrei
#
# UniWRT OS Layer — intent-based networking & VLAN manager for OpenWrt LuCI.
# Licensed under the Apache License 2.0.
#

include $(TOPDIR)/rules.mk

LUCI_TITLE:=UniWRT OS - Intent-based Networks & VLAN manager for LuCI
LUCI_DEPENDS:=+luci-base +rpcd-mod-ucode +luci-lib-uqr
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-uniwrt-os
PKG_VERSION:=0.1.0
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=serbanonofrei <onofreiserban@yahoo.com>

include $(TOPDIR)/feeds/luci/luci.mk

define Package/luci-app-uniwrt-os/conffiles
/etc/config/uniwrt_os
endef

# call BuildPackage - OpenWrt buildroot signature
