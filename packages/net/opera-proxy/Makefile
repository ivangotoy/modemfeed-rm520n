include $(TOPDIR)/rules.mk

PKG_NAME:=opera-proxy
PKG_VERSION:=1.24.0
PKG_RELEASE:=4

PKG_MAINTAINER:=Konstantine Shevlakov <shevlakov@132lan.ru>
PKG_LICENSE:=MIT

PKG_BUILD_DIR:=$(BUILD_DIR)/$(PKG_NAME)-$(PKG_VERSION)

# --- Маппинг OpenWrt ARCH+CPU → имя бинарника на GitHub ---
# Формат имён на GitHub: opera-proxy.linux-<suffix>
#
# OpenWrt $(ARCH) / $(CONFIG_CPU_TYPE)  →  суффикс GitHub
#   mips     / 24kc                     →  mips
#   mipsel   / 24kc                     →  mipsle
#   aarch64  / cortex-a53 и др.         →  arm64
#   arm      / cortex-a7 и др.          →  arm
#   arm      / cortex-a9+vfpv3          →  arm  (armv6 нет, ближайший arm)
#   x86_64   / -                        →  amd64
#   i386     / -                        →  386

ifeq ($(ARCH),mips)
  GOARCH_SUFFIX:=mips
  PKG_HASH:=015ae3c3f37af5ae17e851e6c959260290e46fd4ac3a4278608746598e076d8b
else ifeq ($(ARCH),mipsel)
  GOARCH_SUFFIX:=mipsle
  PKG_HASH:=0a1cd2bcc8f14667786e15bc5e1ccfd4f768c0f0e24e5e851a89170027862ab4
else ifeq ($(ARCH),mips64)
  GOARCH_SUFFIX:=mips64
  PKG_HASH:=774d765d4b4d1ac38565690fe7821c60fe8914d6886797ee97ac48e4bd6ea0cc
else ifeq ($(ARCH),mips64el)
  GOARCH_SUFFIX:=mips64le
  PKG_HASH:=806deeeefb1ed924519d8bbbc3c15189766056cc2d779d7ce464bc292d86be09
else ifeq ($(ARCH),aarch64)
  GOARCH_SUFFIX:=arm64
  PKG_HASH:=195953405674ee02d6e3363a28daef711478397575531b9e14b939a4c4b8440d
else ifeq ($(ARCH),arm)
  GOARCH_SUFFIX:=arm
  PKG_HASH:=a3ad4909def196534d4de211ac086a66443e4a5b80194dbf731f23b914260ba9
else ifeq ($(ARCH),x86_64)
  GOARCH_SUFFIX:=amd64
  PKG_HASH:=88b4d079f781bdfa9e6d66fb5cd777689b8dc6c2ad504f51c0a072f78646cdb2
else ifeq ($(ARCH),i386)
  GOARCH_SUFFIX:=386
  PKG_HASH:=30f89d28c667a7c62fec49fe9def1dc59a78cfea3ed29c967e35e2c173e19a1e
else
  # no release asset for this architecture: the download fails
  GOARCH_SUFFIX:=$(ARCH)
  PKG_HASH:=
endif

PKG_SOURCE_URL:=https://github.com/Alexey71/opera-proxy/releases/download/v$(PKG_VERSION)
PKG_SOURCE:=opera-proxy.linux-$(GOARCH_SUFFIX)
PKG_BUILD_DEPENDS:=upx/host

include $(INCLUDE_DIR)/package.mk

UPX:=$(STAGING_DIR_HOST)/bin/upx
UPX_AVAILABLE:=$(shell [ -x "$(UPX)" ] && echo yes || echo no)

ifeq ($(UPX_AVAILABLE),yes)
define upxcompress
	@echo "Compressing $(1) with UPX..."
	$(UPX) --lzma --best $(1)
endef
else
define upxcompress
	@echo "UPX not found at $(UPX), skipping compression"
endef
endif

define Package/opera-proxy
  SECTION:=net
  CATEGORY:=Network
  TITLE:=Standalone Opera VPN proxy client
  URL:=https://github.com/Alexey71/opera-proxy
  DEPENDS:=
endef

define Package/opera-proxy/description
  Standalone Opera VPN client. Starts a plain HTTP/SOCKS5 proxy server
  forwarding traffic through Opera VPN proxies.
  Supports country selection: EU, AS, AM.
endef

define Package/opera-proxy/conffiles
/etc/config/opera-proxy
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) $(DL_DIR)/$(PKG_SOURCE) $(PKG_BUILD_DIR)/opera-proxy
	chmod +x $(PKG_BUILD_DIR)/opera-proxy
	$(call upxcompress,$(PKG_BUILD_DIR)/opera-proxy)
endef

define Build/Compile
endef

define Package/opera-proxy/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/opera-proxy $(1)/usr/bin/opera-proxy

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) $(CURDIR)/files/opera-proxy.init $(1)/etc/init.d/opera-proxy

	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) $(CURDIR)/files/opera-proxy.config $(1)/etc/config/opera-proxy
endef

$(eval $(call BuildPackage,opera-proxy))
