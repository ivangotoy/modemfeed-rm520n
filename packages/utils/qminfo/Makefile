#
# Copyright (C) 2011-2014 OpenWrt.org
#
# This is free software, licensed under the GNU General Public License v2.
# See /LICENSE for more information.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=qminfo
PKG_VERSION=0.0.3
PKG_RELEASE:=3

include $(INCLUDE_DIR)/package.mk

# CC and the pkg-config wrapper come from OpenWrt: ARCH must not select the
# host cross toolchain triple and its pkg-config path in src/Makefile
MAKE_FLAGS += ARCH=

define Package/$(PKG_NAME)
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=QMI modeminfo
  MAINTAINER:=Konstantine Shevlakov
  DEPENDS:= +libqmi
endef

define Package/$(PKG_NAME)/description
	QMI info
endef

define Package/$(PKG_NAME)/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/$(PKG_NAME) $(1)/usr/bin/
endef

$(eval $(call BuildPackage,$(PKG_NAME)))
