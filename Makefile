ARCHS = armv7 armv7s arm64
TARGET = iphone:clang:7.0:5.0
THEOS_DEVICE_IP = iPod
GO_EASY_ON_ME = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AssistantX

AssistantX_FILES   = AssistantX/AssistantX.x AssistantdX/Core/AXPlatform.m \
                     AssistantdX/Core/AXSettings.m AssistantdX/Core/AXLog.m
AssistantX_CFLAGS  = -IAssistantdX/Core -IAssistantdX/Plugin
AssistantX_LDFLAGS = -lsubstrate

AssistantX_FRAMEWORKS = Foundation UIKit

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AssistantdX
SUBPROJECTS += AssistantX-Settings
include $(THEOS_MAKE_PATH)/aggregate.mk

after-all::
	@AX_RELEASE="$(if $(findstring DEBUG,$(THEOS_SCHEMA)),,1)" sh "$(THEOS_PROJECT_DIR)/build-plugins.sh"

before-package::
	@python3 "$(THEOS_PROJECT_DIR)/tools/model/axm.py" record \
		"$(THEOS_STAGING_DIR)/var/mobile/Library/Application Support/AssistantX/ASR"

after-install::
	install.exec "killall -9 SpringBoard && killall -9 assistantd"
