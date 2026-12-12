THEOS ?= $(HOME)/theos
TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless
AQ_PACKAGE_VERSION := $(shell awk -F': *' '$$1=="Version"{print $$2; exit}' control)
AQ_CORE_DERIVED_DATA ?= $(CURDIR)/.build/core-p2p
AQ_SOURCE_PACKAGES_DIR ?= $(AQ_CORE_DERIVED_DATA)/SourcePackages
AQ_MODERN_PROGRESS_BUILD_DIR ?= $(CURDIR)/.build/modern-progress

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := AirQuick
AirQuick_FILES := $(wildcard Sources/AirQuickTweak/*.m Sources/AirQuickTweak/*.mm Sources/AirQuickTweak/*.x Sources/AirQuickTweak/*.xm)
AirQuick_CFLAGS := -fobjc-arc
AIRQUICK_MODERN ?= 1
AirQuick_CFLAGS += -DAQ_MODERN_INTEGRATION=$(AIRQUICK_MODERN)
AirQuick_FRAMEWORKS := Foundation CoreGraphics ImageIO
AirQuick_LIBRARIES := substrate
AirQuick_LDFLAGS := -F"$(AQ_CORE_DERIVED_DATA)/Build/Products/Release-iphoneos" -framework AirQuickCore

include $(THEOS_MAKE_PATH)/tweak.mk

TOOL_NAME := AirQuickWiFiHelper AirQuickBLEPermission
AirQuickWiFiHelper_FILES := Sources/AirQuickWiFiHelper/main.m Sources/AirQuickWiFiHelper/AQWiFiJoiner.m
AirQuickWiFiHelper_ARCHS := arm64
AirQuickWiFiHelper_CFLAGS := -fobjc-arc -Wall -Wextra -Wno-unused-parameter
AirQuickWiFiHelper_FRAMEWORKS := Foundation
AirQuickWiFiHelper_CODESIGN_FLAGS := -SSources/AirQuickWiFiHelper/entitlements.plist
AirQuickWiFiHelper_INSTALL_PATH := /usr/libexec
AirQuickBLEPermission_FILES := Sources/AirQuickBLEPermission/main.c
AirQuickBLEPermission_ARCHS := arm64
AirQuickBLEPermission_CFLAGS := -std=c11 -Wall -Wextra -Werror
AirQuickBLEPermission_LIBRARIES := sqlite3
AirQuickBLEPermission_CODESIGN_FLAGS := -S
AirQuickBLEPermission_INSTALL_PATH := /usr/libexec
include $(THEOS_MAKE_PATH)/tool.mk

BUNDLE_NAME := AirQuickPrefs
AirQuickPrefs_FILES := $(wildcard Sources/AirQuickPrefs/*.m)
AirQuickPrefs_RESOURCE_DIRS := Sources/AirQuickPrefs/Resources
AirQuickPrefs_FRAMEWORKS := UIKit Foundation
AirQuickPrefs_LDFLAGS := -F"$(CURDIR)/Sources/AirQuickPrefs/Stubs" -framework Preferences
AirQuickPrefs_INSTALL_PATH := /Library/PreferenceBundles
AirQuickPrefs_CFLAGS := -fobjc-arc -Wall -Wextra -Wno-unused-parameter -DAQ_PACKAGE_VERSION=\"$(AQ_PACKAGE_VERSION)\"
include $(THEOS_MAKE_PATH)/bundle.mk

.PHONY: verify-core-framework
verify-core-framework:
	@set -e; key=$$(./scripts/core-build-key.sh); cd "$(AQ_CORE_DERIVED_DATA)"; \
	  receipt="$$PWD/airquick-framework-$$key.sha256"; cd Build/Products/Release-iphoneos; \
	  shasum -a 256 -c "$$receipt" || \
	    { echo "Core does not match current build inputs; run scripts/build-package.sh" >&2; exit 1; }

after-stage:: verify-core-framework
	@test -n "$(AQ_PACKAGE_VERSION)" || { echo "Missing Version in control" >&2; exit 1; }
	plutil -replace CFBundleShortVersionString -string "$(AQ_PACKAGE_VERSION)" "$(THEOS_STAGING_DIR)/Library/PreferenceBundles/AirQuickPrefs.bundle/Info.plist"
	@cd "$(CURDIR)" && shasum -a 256 -c "$(AQ_MODERN_PROGRESS_BUILD_DIR)/source.sha256"
	@cd "$(AQ_MODERN_PROGRESS_BUILD_DIR)" && shasum -a 256 -c helpers.sha256
	mkdir -p "$(THEOS_STAGING_DIR)/usr/lib"
	@for version in 18 27; do \
	  cp "$(AQ_MODERN_PROGRESS_BUILD_DIR)/ios$$version/AirQuickModernProgress.dylib" "$(THEOS_STAGING_DIR)/usr/lib/AirQuickModernProgress$$version.dylib" || exit 1; \
	  ldid -S "$(THEOS_STAGING_DIR)/usr/lib/AirQuickModernProgress$$version.dylib" || exit 1; \
	done
	mkdir -p "$(THEOS_STAGING_DIR)/Library/Frameworks/AirQuickCore.framework" "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick"
	cp "$(AQ_CORE_DERIVED_DATA)/Build/Products/Release-iphoneos/AirQuickCore.framework/AirQuickCore" "$(AQ_CORE_DERIVED_DATA)/Build/Products/Release-iphoneos/AirQuickCore.framework/Info.plist" "$(THEOS_STAGING_DIR)/Library/Frameworks/AirQuickCore.framework/"
	ldid -S "$(THEOS_STAGING_DIR)/Library/Frameworks/AirQuickCore.framework/AirQuickCore"
	cp LICENSE "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/"
	cp AirQuickCore/vendor/NearDrop/UNLICENSE "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/NearDrop-UNLICENSE"
	cp "$(AQ_SOURCE_PACKAGES_DIR)/checkouts/swift-protobuf/LICENSE.txt" "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/SwiftProtobuf-LICENSE"
	cp "$(AQ_SOURCE_PACKAGES_DIR)/checkouts/SwiftECC/LICENSE" "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/SwiftECC-LICENSE"
	cp "$(AQ_SOURCE_PACKAGES_DIR)/checkouts/BigInt/LICENSE" "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/BigInt-LICENSE"
	cp "$(AQ_SOURCE_PACKAGES_DIR)/checkouts/ASN1/LICENSE" "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/ASN1-LICENSE"
	cp AirQuickCore/licenses/GPL-3.0-only.txt "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/"
	cp AirQuickCore/vendor/google-nearby/licenses/* "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/"
	cp AirQuickCore/THIRD_PARTY_NOTICES.md "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick/THIRD_PARTY_NOTICES.md"
