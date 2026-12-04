<div align="center">
<img src="./AssistantX-Settings/Resources/AssistantX.png" width=20% height=20%>
<h1>AssistantX</h1>
</div>

Dictation and Siri ACE server for iOS 5 to 7 with offline speech recognition, custom server support and plugins.

## Functionality

`AssistantdX` hooks `assistantd` and redirects ACE requests to a local "server". Speech recognition is done by the engine in `AssistantdX/ASR`, and then processed accordingly.

Speech models are installed per language in `/var/mobile/Library/Application Support/AssistantX/ASR`.

Small talk comes from `Personality/`, for mostly hardcoded responses that don't require the complicated logic of an intent bundle.

`AssistantX` can also be used to redirect ACE requests to an external server, bypassing local processing, has specific configurations for responding to a request remotely or locally, or only for dictation.

## Languages

Adding a language requires a speech model, a phrase file and the strings for each plugin.

The model is converted from a NeMo FastConformer CTC model and calibrated with 16 kHz recordings, needs Python, numpy and PyYAML. The resulting `.axm` is installed from Speech Models in Settings.

```sh
tools/model/make-model.sh model.nemo es calibration.tsv es.axm
```

Phrases file must be in `Personality/<language>.txt`, following the format described in `Personality/en.txt`, and each plugin needs its strings in `<language>.lproj/Localizable.strings`.

## Plugins

Intents are loaded from bundles in `/Library/Application Support/AssistantX/Plugins`. The plugin API, the manifest keys and how to build one are documented in [Plugins/README.md](Plugins/README.md).

## Repository layout

```
AssistantX/            SpringBoard tweak
AssistantdX/
  ASR/                 speech engine
  Core/                intents, ACE objects, settings, languages, models
  Plugin/              plugin host and SDK
  Server/              builtin server
  Vendor/speex/        Speex decoder
AssistantX-Settings/   Settings pane
Plugins/               bundled plugins
Personality/           phrase files and their compiler
example-plugin/        example plugin
tools/model/           speech model conversion
layout/                packaged files
```

## Building

Building requires [Theos](https://theos.dev) with the iOS 6.0 and 7.0 SDKs, and `ldid`. The plugins and phrase files are built  with the tweak.

```sh
make
make package
make do
```

## Licenses

- `en.axm` from NVIDIA's parakeet-tdt_ctc-110m (CC-BY-4.0). See `layout/var/mobile/Library/Application Support/AssistantX/ASR/MODEL-LICENSE.txt`.
- Speex: `AssistantdX/Vendor/speex/COPYING`.
- Skyglow File Picker (GPLv3): `AssistantX-Settings/Vendor/SFPFilePicker/LICENSE`.
