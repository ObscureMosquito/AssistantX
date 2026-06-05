<div align="center">
<img src="./AssistantX-Settings/Resources/AssistantX.png" width=20% height=20%>
<h1>Assistant-X</h1>
</div>

A fully offline Siri for iOS 6. AssistantX hooks `assistantd`, runs speech
recognition locally with [PocketSphinx](https://github.com/cmusphinx/pocketsphinx),
and synthesizes the response objects Apple's server would have sent, so Siri
works with no network at all. Intents are **loadable plugins**: anyone can add
new commands by dropping a `.asxplugin` bundle on the device, no recompiling.

Targets armv7 and armv7s, currently supports only iOS 6.0 - 6.1.4.

#### This project is not complete, help with voice recognition would be appreciated!

## How it works

### Offline pipeline

The daemon-side tweak (`AssistantdX`) does three things:

1. **Stubs the network.** `ADAceConnection` is neutered, since there's no outbound request, AssistantX fakes its own request id per session and tells the daemon to accept it.

2. **Recognizes locally.** An AudioQueue tap captures the mic before encoding and
   feeds it to PocketSphinx (`AXSphinx`). On end-of-utterance it decodes the
   buffered audio to text.

3. **Plays the server.** From the recognized text it builds the same `SAObject`
   sequence Apple's server returns: `SASSpeechRecognized` → a `SAUIAddViews`
   response → `SARequestCompleted`, and injects them through the daemon's own
   ingress. The daemon's dispatch table renders them as if they came from Apple.

A small SpringBoard tweak (`AssistantX.x`) forces offline activation to be
accepted.

### Recognizer

PocketSphinx runs in n-gram **language-model** mode. Accuracy is decent at best, this is the tweak's weak point (any help is appreciated on this :D). Higher accuracy comes from keeping the model _tight_: a small vocabulary of exactly the commands that are installed, so the decoder can't wander into unrelated words.

The model is **composed on-device from the enabled plugins** (see below), cached
under `/var/mobile/Library/Caches/AssistantX/`, and only rebuilt when the set of
enabled plugins changes.

### Plugins

Every intent is a plugin. A plugin is a bundle:

```
Timer.asxplugin/
  Info.plist        manifest
  Timer.dylib       thin armv7 Mach-O, built against the plugin SDK
  vocab.corpus      the phrasings this plugin recognizes
  vocab.dict        pronunciations (generated from vocab.corpus)
```

At daemon startup the host (`AXPluginLoader`) scans
`/Library/Application Support/AssistantX/Plugins/`, and for each bundle: checks
the per-plugin enable toggle, validates the manifest and ABI, `dlopen`'s the
dylib, and calls its one exported entry point, handing over a versioned API
vtable. The plugin registers its intents through that vtable. Each plugin also
contributes its `vocab.corpus`/`vocab.dict`, and the host composes them into the recognizer model.

**A plugin brings both its code and its language.**

Because the entire host API is reached through the vtable, a plugin links
against Foundation alone, it has _no_ link-time dependency on the tweak, and
the host can grow the API without breaking already-built plugins.

#### Crash isolation

Every call into plugin code is wrapped in `@try/@catch`: a caught exception is contained and flags the plugin on its first fault, the daemon
keeps running. A **hard** crash (segfault) still takes `assistantd` down and
iOS relaunches it, and the offending
plugin is flagged in the prefs and shown with a ⚠️ in Settings, and is skipped so it can't brick Siri in a relaunch loop. The
crashed row explains what happened when tapped, choosing **Enable** clears the
flag and tries it again. A clean run also clears the flag automatically.

## Repository layout

```
AssistantX/                  SpringBoard-side tweak (offline activation)
AssistantdX/
  Core/                      daemon plumbing: audio tap, PocketSphinx, network
                             stub, SAObject synthesis, intent registry, reply router
  Plugin/                    the plugin host: ABI/SDK headers, loader, vtable,
                             on-device model composer, crash guard
Plugins/                     the bundled (built-in) intents — one dir per plugin
example-plugin/              a standalone third-party plugin template
AssistantX-Settings/         preference bundle (the AssistantX settings pane)
AssistantX-Settings-Loader/  injects the pane under Settings > General > Siri
Voice Recognition/           PocketSphinx (trimmed source + prebuilt armv7 lib) + Model Generator
layout/                      files shipped in the .deb (acoustic model; plugins added at build time)
build-plugins.sh             compiles the bundled plugins into layout (run by the root Makefile)
control                      .deb metadata
```

## Building & installing

Requires [Theos](https://theos.dev) with the iOS 6 SDK, and `ldid`.

```sh
make          # builds AND compiles the bundled plugins into layout/
make package  # build the .deb
make do       # package + install + respring (set THEOS_DEVICE_IP)
```

The bundled plugins are compiled by `build-plugins.sh` straight into `layout/.../Plugins/`, so they ship in the
package and are enabled by default. The acoustic model (`en-us/`) is also under `layout/` and ships with the package.

To regenerate the built-in plugins' `vocab.corpus` after changing their
phrasings: `python3 "Voice Recognition/Model Generator/generate_plugin_corpora.py"`.

`Plugins/CrashTest` is a diagnostic plugin (it crashes on purpose to exercise
the crash guard); it's marked `AXTestOnly` so it's left out of normal builds.
Include it with `AX_TEST=1 make do`, then say "crash now" or "crash on load".

## Writing your own plugin

A third-party plugin ships as its own `.deb` that drops a `.asxplugin` into
AssistantX's plugin directory and `Depends:` on the tweak. **`example-plugin/`
is a complete, buildable template** (a "flip a coin" intent).

### 1. The intent

Conform to `<AXIntent>` and return a response (or `nil` to pass). Reach the host
through the SDK shim (`AssistantXPluginSDK.h`), which gives you the host API by
plain C names:

```objc
#import "AssistantXPluginSDK.h"

@interface CoinIntent : NSObject <AXIntent> @end
@implementation CoinIntent
- (id)responseForText:(NSString *)text refId:(NSString *)refId {
    if ([[text lowercaseString] rangeOfString:@"coin"].location == NSNotFound) return nil;
    NSString *side = (arc4random() & 1) ? @"Heads." : @"Tails.";
    return AXSynthAddViewsWithUtterance(side, refId);
}
@end
```

Optional `<AXIntent>` methods: `-priority` (higher checked first),
`-dismissAfterResponse` (close Siri after speaking), `-listenAfterResponse`
(reopen the mic for a follow-up).

For richer responses the vtable also offers confirmation prompts
(`AXSynthConfirmationResponse`), snippet/view builders (`AXBuildAddViews`,
`AXAceMakeObject`), direct AceObject injection (`AXInjectAceObject`), and a reply
router for async/deferred answers — see `AssistantXPlugin.h` for the full API.

### 2. The entry point

Export exactly one symbol. The host calls it (only after the user enables you)
with its vtable; wire the shim and register your intents:

```objc
const AXPluginInterface *AXPluginMain(const AXHostAPI *host, uint32_t hostABIVersion) {
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) return NULL;
    AXPluginSDKInit(host);
    AXRegisterIntent([[[CoinIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize  = sizeof(iface);
    iface.abiVersion  = AX_PLUGIN_ABI_VERSION;
    iface.identifier  = "com.example.assistantx.plugin.coin";
    iface.displayName = "Coin Flip";
    iface.version     = "1.0";
    return &iface;
}
```

### 3. Your words

The recognizer can only hear words it knows, so declare your phrasings in
`vocab.corpus` (one example sentence per line):

```
flip a coin
flip the coin
heads or tails
```

`make` generates `vocab.dict` (pronunciations) from it via the CMU dictionary
and reports any words it can't pronounce, for you to add by hand. Both files go
in your bundle; the host folds them into the on-device model when your plugin is
enabled.

### 4. The manifest (`Info.plist`)

| Key                  | Type   | Required | Meaning                                             |
| -------------------- | ------ | -------- | --------------------------------------------------- |
| `AXBundleIdentifier` | String | ✓        | reverse-DNS id; the enable toggle keys on it        |
| `AXDisplayName`      | String | ✓        | shown in the prefs list                             |
| `AXPluginVersion`    | String | ✓        | your plugin's version                               |
| `AXABIVersion`       | Number | ✓        | `AX_PLUGIN_ABI_VERSION` you built against (`65537`) |
| `AXExecutable`       | String | ✓        | dylib filename inside the bundle                    |
| `AXMinHostVersion`   | String | —        | refuse to load on older hosts                       |

### 5. Build & ship

```sh
cd example-plugin
make package
```

To build outside this repo, copy the SDK pieces the Makefile references — the
headers `AssistantXPlugin.h`, `AXIntent.h`, `AXReplyRouter.h`,
`AssistantXPluginSDK.h`, the shim `AssistantXPluginSDK.m`, plus `build_dict.py`
and a CMU pronouncing dictionary — and repoint the `AX`/`GEN`/`CMUDICT`
variables.

## Enabling plugins

Every installed plugin is **enabled by default**. To turn one off, open
**Settings → General → Siri → AssistantX** and flip its switch.

Toggles are stored as explicit overrides in
`/var/mobile/Library/Preferences/com.skyglow.assistantx.plist`
(`PluginsEnabled` → `{ <identifier>: <bool> }`); anything not listed is on.
