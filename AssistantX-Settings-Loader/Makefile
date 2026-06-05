TARGET := iphone:clang:7.0:5.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AssistantX-Settings-Loader

AssistantX-Settings-Loader_FILES = Tweak.x
AssistantX-Settings-Loader_FRAMEWORKS = UIKit
AssistantX-Settings-Loader_PRIVATE_FRAMEWORKS = Preferences
AssistantX-Settings-Loader_CFLAGS = -fobjc-arc
AssistantX-Settings-Loader_LDFLAGS += -F$(THEOS)/sdks/iPhoneOS7.0.sdk/System/Library/PrivateFrameworks
ADDITIONAL_CFLAGS += -D"API_AVAILABLE(...)= " -D"API_DEPRECATED(...)= " -D"API_UNAVAILABLE(...)= "

include $(THEOS_MAKE_PATH)/tweak.mk
