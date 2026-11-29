THEOS ?= $(HOME)/theos
TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless
include $(THEOS)/makefiles/common.mk

TWEAK_NAME := AirQuickDiagnostics
AirQuickDiagnostics_FILES := Tweak.x Capability.m
AirQuickDiagnostics_CFLAGS := -fobjc-arc -Wall -Wextra
AirQuickDiagnostics_FRAMEWORKS := Foundation
include $(THEOS_MAKE_PATH)/tweak.mk

TOOL_NAME := airquick-diagnostics-logger
airquick-diagnostics-logger_FILES := Logger.m Filter.m Report.m
airquick-diagnostics-logger_CFLAGS := -fobjc-arc -Wall -Wextra
airquick-diagnostics-logger_FRAMEWORKS := Foundation
airquick-diagnostics-logger_CODESIGN_FLAGS := -SLogger.entitlements.plist
airquick-diagnostics-logger_INSTALL_PATH := /usr/libexec
include $(THEOS_MAKE_PATH)/tool.mk

SUBPROJECTS += App
include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	mkdir -p "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick.diagnostics"
	cp ../LICENSE README.md licenses/* "$(THEOS_STAGING_DIR)/usr/share/doc/com.yyyywaiwai.airquick.diagnostics/"
