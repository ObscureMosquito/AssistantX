ARCHS = armv7 armv7s arm64
TARGET = iphone:clang:7.0:5.0
GO_EASY_ON_ME = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AssistantdX

AssistantdX_FILES = \
	Server/AXMain.m \
	Core/AXPlatform.m \
	Core/AXDeviceState.m \
	Core/AXInject.xm \
	Core/AXLog.m \
	Core/AXNumbers.c \
	Core/AXASRRecognizer.m \
	Core/AXRecognizer.m \
	Core/AXAceSynth.m \
	Core/AXResponseBuilder.m \
	Core/AXIntentRegistry.m \
	Core/AXPhrases.m \
	Core/AXPersonality.m \
	Core/AXDisambiguation.m \
	Core/AXLocation.m \
	Core/AXNetwork.m \
	Core/AXSettings.m \
	Core/AXLanguage.m \
	Core/AXModels.m \
	Plugin/AXHostAPI.m \
	Plugin/AXPluginLoader.m \
	Plugin/AXPluginStrings.m \
	Server/AXServer.m \
	Server/AXSpeexDecoder.m \
	Server/AXTransport.xm \
	$(ASR_FILES) \
	$(SPEEX_FILES)

ASR_FILES = ASR/axm.c ASR/ops.c ASR/engine.c ASR/vad.c ASR/pieces.c \
	ASR/kernels/a5k3x3.S ASR/kernels/a5_quant.S ASR/kernels/a5_ops.S \
	ASR/kernels/a7k3x3.S ASR/kernels/a7_ops.S

$(foreach f,$(filter %.c,$(ASR_FILES)),$(eval $(f)_CFLAGS = -O3 -ffp-contract=off))

SPEEX_FILES = $(addprefix Vendor/speex/libspeex/, \
	bits.c cb_search.c exc_10_16_table.c exc_10_32_table.c \
	exc_20_32_table.c exc_5_256_table.c exc_5_64_table.c exc_8_128_table.c \
	filters.c gain_table.c gain_table_lbr.c hexc_10_32_table.c hexc_table.c \
	high_lsp_tables.c lpc.c lsp.c lsp_tables_nb.c ltp.c modes.c modes_wb.c \
	nb_celp.c quant_lsp.c sb_celp.c speex.c speex_callbacks.c stereo.c \
	vbr.c vq.c window.c)

$(foreach f,$(SPEEX_FILES),$(eval $(f)_CFLAGS = -O2))

AssistantdX_CFLAGS = -ICore \
                     -IPlugin \
                     -IServer \
                     -IASR \
                     -IVendor/speex/include \
                     -DFLOATING_POINT -DVAR_ARRAYS -DEXPORT=

AssistantdX_FRAMEWORKS = Foundation AudioToolbox Accelerate CoreLocation SystemConfiguration
AssistantdX_PRIVATE_FRAMEWORKS = AssistantServices

include $(THEOS_MAKE_PATH)/tweak.mk
