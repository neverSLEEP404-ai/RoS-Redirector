ARCHS = arm64
TARGET = iphone:clang:latest:14.0
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Redirector
Redirector_FILES = Redirector.m fishhook.c
Redirector_CFLAGS = -fobjc-arc
Redirector_LDFLAGS = -framework Foundation

include $(THEOS_MAKE_PATH)/tweak.mk