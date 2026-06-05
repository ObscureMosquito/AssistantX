ARCHS = armv7
TARGET = iphone:clang:6.0:6.0
THEOS_DEVICE_IP = iPod
GO_EASY_ON_ME = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AssistantX

AssistantX_FILES   = AssistantX/AssistantX.x
AssistantX_CFLAGS  = -ICore
AssistantX_LDFLAGS = -lsubstrate

AssistantX_FRAMEWORKS = Foundation UIKit

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += AssistantdX
SUBPROJECTS += AssistantX-Settings
SUBPROJECTS += AssistantX-Settings-Loader
include $(THEOS_MAKE_PATH)/aggregate.mk

after-all::
	@sh "$(THEOS_PROJECT_DIR)/build-plugins.sh"

after-install::
	install.exec "killall -9 SpringBoard && killall -9 assistantd"
