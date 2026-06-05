TARGET := iphone:clang:7.0:5.0
ARCHS = armv7

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AssistantX-Settings

AssistantX-Settings_FILES = AXSRootListController.m
AssistantX-Settings_FRAMEWORKS = UIKit
AssistantX-Settings_PRIVATE_FRAMEWORKS = Preferences
AssistantX-Settings_INSTALL_PATH = /Library/PreferenceBundles
AssistantX-Settings_CFLAGS = -fobjc-arc
AssistantX-Settings_LDFLAGS += -F$(THEOS)/sdks/iPhoneOS7.0.sdk/System/Library/PrivateFrameworks
ADDITIONAL_CFLAGS += -D"API_AVAILABLE(...)= " -D"API_DEPRECATED(...)= " -D"API_UNAVAILABLE(...)= "

include $(THEOS_MAKE_PATH)/bundle.mk
