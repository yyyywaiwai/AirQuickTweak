THEOS ?= $(HOME)/theos
TARGET := iphone:clang:latest:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME := rootless
include $(THEOS)/makefiles/common.mk
APPLICATION_NAME := AirQuickDiagnosticsApp
AirQuickDiagnosticsApp_FILES := App.m ../Report.m
AirQuickDiagnosticsApp_FRAMEWORKS := UIKit Foundation
AirQuickDiagnosticsApp_CFLAGS := -fobjc-arc -Wall -Wextra
AirQuickDiagnosticsApp_CODESIGN_FLAGS := -Sentitlements.plist
include $(THEOS_MAKE_PATH)/application.mk
