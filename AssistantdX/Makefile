ARCHS = armv7
TARGET = iphone:clang:6.0:6.0
GO_EASY_ON_ME = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AssistantdX

AssistantdX_FILES = \
	Core/AXAudioTap.xm \
	Core/AXInject.xm \
	Core/AXSphinx.m \
	Core/AXAceSynth.m \
	Core/AXConfig.m \
	Core/AXResponseBuilder.m \
	Core/AXIntentRegistry.m \
	Core/AXReplyRouter.m \
	Plugin/AXHostAPI.m \
	Plugin/AXPluginLoader.m \
	Plugin/AXModelComposer.m \
	Plugin/AXCrashGuard.m

AssistantdX_CFLAGS = -ICore \
                     -IPlugin \
                     -I../Voice\ Recognition/pocketsphinx/include \
                     -I../Voice\ Recognition/pocketsphinx/build-ios-armv7/include
AssistantdX_LDFLAGS = ../Voice\ Recognition/pocketsphinx/build-ios-armv7/libpocketsphinx.a
AssistantdX_FRAMEWORKS = Foundation AudioToolbox
AssistantdX_PRIVATE_FRAMEWORKS = AssistantServices

include $(THEOS_MAKE_PATH)/tweak.mk
