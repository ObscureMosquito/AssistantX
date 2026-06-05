#   make            build Coin.asxplugin into the staging tree
#   make package    build the .deb (installs the plugin to the device)
#   make clean

PLUGIN  := Coin
ID      := com.example.assistantx.plugin.coin
ARCH    := armv7

THEOS   ?= /Users/mauro/theos
SDK     := $(THEOS)/sdks/iPhoneOS6.0.sdk
AX      := ../AssistantdX
SHIM    := $(AX)/Plugin/AssistantXPluginSDK.m
GEN     := ../Voice Recognition/Model Generator
CMUDICT := ../Voice Recognition/pocketsphinx/model/en-us/cmudict-en-us.dict

CLANG := $(shell xcrun --sdk iphoneos --find clang 2>/dev/null || echo clang)
LDID  := $(shell command -v ldid 2>/dev/null)

INSTALL_DIR := /Library/Application Support/AssistantX/Plugins
STAGE       := .pkg
BUNDLE      := $(STAGE)$(INSTALL_DIR)/$(PLUGIN).asxplugin

.PHONY: all package clean

all: bundle

vocab.dict: vocab.corpus
	python3 "$(GEN)/build_dict.py" vocab.corpus "$(CMUDICT)" vocab.dict

bundle: $(PLUGIN).m vocab.dict Info.plist
	rm -rf "$(BUNDLE)"
	mkdir -p "$(BUNDLE)"
	$(CLANG) -arch $(ARCH) -isysroot "$(SDK)" -miphoneos-version-min=6.0 -Wall -O2 \
	  -I"$(AX)/Plugin" -I"$(AX)/Core" -dynamiclib -framework Foundation \
	  -install_name $(PLUGIN).dylib -o "$(BUNDLE)/$(PLUGIN).dylib" $(PLUGIN).m "$(SHIM)"
	cp Info.plist "$(BUNDLE)/Info.plist"
	cp vocab.corpus vocab.dict "$(BUNDLE)/"
ifneq ($(LDID),)
	$(LDID) -S "$(BUNDLE)/$(PLUGIN).dylib"
endif
	@echo "built $(BUNDLE)"

package: bundle
	mkdir -p "$(STAGE)/DEBIAN"
	cp control "$(STAGE)/DEBIAN/control"
	find "$(STAGE)" -type d -exec chmod 755 {} +
	chmod -R a+rX "$(STAGE)/Library"
	dpkg-deb --root-owner-group -Zgzip -b "$(STAGE)" "$(ID).deb"
	@echo "built $(ID).deb"

clean:
	rm -rf "$(STAGE)" vocab.dict *.deb
