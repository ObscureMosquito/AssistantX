TARGET := iphone:clang:7.0:5.0
ARCHS = armv7 armv7s arm64

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AssistantX-Settings

AssistantX-Settings_FILES = AXSRootListController.m AXSServerOptionsListController.m AXSPrefs.m \
                            AXSModelsListController.m AXSShared.m AXSModelFile.c \
                            $(SFP_FILES)
SFP_FILES = Vendor/SFPFilePicker/SFPFilePicker.m Vendor/SFPFilePicker/SFPUploadViewController.m \
            Vendor/SFPFilePicker/SFPEmbeddedAssets.m Vendor/SFPFilePicker/HTTP/SFHTTPServer.m
$(foreach f,$(SFP_FILES),$(eval $(f)_CFLAGS = -fno-objc-arc))
AssistantX-Settings_FRAMEWORKS = UIKit CoreGraphics
AssistantX-Settings_PRIVATE_FRAMEWORKS = Preferences
AssistantX-Settings_INSTALL_PATH = /Library/PreferenceBundles
AssistantX-Settings_CFLAGS = -fobjc-arc -I../AssistantdX/Core
AssistantX-Settings_LDFLAGS += -F$(THEOS)/sdks/iPhoneOS7.0.sdk/System/Library/PrivateFrameworks
ADDITIONAL_CFLAGS += -D"API_AVAILABLE(...)= " -D"API_DEPRECATED(...)= " -D"API_UNAVAILABLE(...)= "

include $(THEOS_MAKE_PATH)/bundle.mk
