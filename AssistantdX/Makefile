ARCHS = armv7
TARGET = iphone:clang:6.0:6.0
GO_EASY_ON_ME = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AssistantdX

AssistantdX_FILES = \
	Core/AXAudioTap.xm \
	Core/AXInject.xm \
	Core/AXVosk.m \
	Core/AXRecognizer.m \
	Core/AXAceSynth.m \
	Core/AXConfig.m \
	Core/AXResponseBuilder.m \
	Core/AXIntentRegistry.m \
	Core/AXReplyRouter.m \
	Plugin/AXHostAPI.m \
	Plugin/AXPluginLoader.m \
	Plugin/AXGrammarComposer.m \
	Plugin/AXCrashGuard.m

# Prebuilt vosk/kaldi/openfst stack + modern static libc++ (see
# Vosk/README.md; rebuilt from the New/vosk-ios6 workspace). AXVosk.m
# only needs vosk_api.h (pure C API); the C++ is confined to the
# archives and the static libc++ keeps it off the 2012 system runtime.
VOSK = ../Vosk

AssistantdX_CFLAGS = -ICore \
                     -IPlugin \
                     -I$(VOSK)/include
AssistantdX_LDFLAGS = $(VOSK)/lib/libvosk.a \
                      $(VOSK)/lib/kaldi-online2.a \
                      $(VOSK)/lib/kaldi-decoder.a \
                      $(VOSK)/lib/kaldi-ivector.a \
                      $(VOSK)/lib/kaldi-gmm.a \
                      $(VOSK)/lib/kaldi-tree.a \
                      $(VOSK)/lib/kaldi-feat.a \
                      $(VOSK)/lib/kaldi-lat.a \
                      $(VOSK)/lib/kaldi-lm.a \
                      $(VOSK)/lib/kaldi-rnnlm.a \
                      $(VOSK)/lib/kaldi-hmm.a \
                      $(VOSK)/lib/kaldi-nnet3.a \
                      $(VOSK)/lib/kaldi-transform.a \
                      $(VOSK)/lib/kaldi-cudamatrix.a \
                      $(VOSK)/lib/kaldi-matrix.a \
                      $(VOSK)/lib/kaldi-fstext.a \
                      $(VOSK)/lib/kaldi-util.a \
                      $(VOSK)/lib/kaldi-base.a \
                      $(VOSK)/lib/libfst.a \
                      $(VOSK)/lib/libfstngram.a \
                      $(VOSK)/lib/libfstlookahead.a \
                      $(VOSK)/lib/libc++.a \
                      $(VOSK)/lib/libc++abi.a
AssistantdX_FRAMEWORKS = Foundation AudioToolbox Accelerate
AssistantdX_PRIVATE_FRAMEWORKS = AssistantServices

include $(THEOS_MAKE_PATH)/tweak.mk
