# Plugins

Intents used by AssistantX, apart from small talk, use a plugin. The folders here are said bundled plugins,  `example-plugin/` in the repository root is a small one for demonstration purposes.

## Bundle

A plugin is installed as a bundle in `/Library/Application Support/AssistantX/Plugins`:

```
Coin.asxplugin/
  Info.plist
  Coin.dylib
  en.lproj/Localizable.strings
```

The dylib exports `AXPluginMain`. AssistantX calls it once when the plugin is enabled and the plugin registers its intents there. Plugins link against Foundation and use the host API they receive, so they don't depend on the tweak's own binaries or a specific iOS version.

### Info.plist

| Key                        | Required | Value                                         |
| -------------------------- | -------- | --------------------------------------------- |
| `AXBundleIdentifier`       | yes      | reverse-DNS identifier                        |
| `AXDisplayName`            | yes      | name in Settings                              |
| `AXPluginVersion`          | yes      | plugin version                                |
| `AXExecutable`             | yes      | dylib file name                               |
| `AXABIVersion`             | yes      | `AX_PLUGIN_ABI_VERSION` at build time (65536) |
| `AXMinHostVersion`         | no       | lowest AssistantX version                     |
| `AXMinimumOSVersion`       | no       | lowest iOS version                            |
| `AXAnswerLocallyByDefault` | no       | answer locally even with a server set         |

A plugin built for another ABI major version is skipped.

## Entry point

```objc
const AXPluginInterface* AXPluginMain(const AXHostAPI* host, uint32_t hostABIVersion)
{
    if ((hostABIVersion >> 16) != AX_PLUGIN_ABI_MAJOR) {
        return NULL;
    }

    AXPluginSDKInit(host);
    AXRegisterIntent([[[CoinIntent alloc] init] autorelease]);

    static AXPluginInterface iface;
    iface.structSize = sizeof(iface);
    iface.abiVersion = AX_PLUGIN_ABI_VERSION;
    iface.identifier = "com.example.assistantx.plugin.coin";
    iface.displayName = "Coin Flip";
    iface.version = "1.0";
    return &iface;
}
```

`AXPluginSDKInit` stores the host pointer for the functions in `AssistantXPluginSDK.h`. Compile `AssistantdX/Plugin/AssistantXPluginSDK.m` into the plugin to use them. The raw function table is `AXHostAPI` in `AssistantdX/Plugin/AssistantXPlugin.h`.

## Intents

The protocols are in `AssistantdX/Core/AXIntent.h`.

`AXLocalizedIntent` supports multiple languages. `-parsers` returns a dictionary of parsers keyed by language code. AssistantX runs the parser for Siri's language, and its `-requestForText:` turns the text into a request object of the plugin's case, or returns nil when the text isn't for this plugin. `-responseForRequest:refId:` then acts on that request.

`AXIntent` is simpler, it has a single `-responseForText:refId:` that reads the text itself.

The text is parsed in lowercase with single spaces and numbers as words. `AXRequestShownText` has the request as it was shown exactly.

Optional Methods:

- `-priority`: intents with a higher value are asked first, the default is 0
- `-dismissAfterResponse`: closes Siri after the reply is spoken
- `-listenAfterResponse`: opens the microphone again after the reply, and this intent gets the next request first
- `-contextCleared`: called when Siri closes
- `-requestForToken:`: handles tokens sent by the plugin's buttons and list rows, `AXLocalizedIntent` only

A response is an `SAUIAddViews` built with the SDK, or nil if the intent doesn't handle the request.

### Answering later

An intent that responds asynchronously returns `AXDeferredResponseSentinel()`, then sends its views with `AXInjectAceObject` and ends the request with `AXSynthRequestCompleted` using its `refId`. Injecting must happen after the sentinel is returned.

## Host API

All functions are declared in `AssistantdX/Plugin/AssistantXPluginSDK.h`.

### Responses

- `AXSynthAddViewsWithUtterance`: a spoken and shown reply
- `AXSynthRequestCompleted`, `AXSynthRequestCompletedWithCallbacks`: ends a request
- `AXSynthCloseAssistant`: closes Siri
- `AXSynthConfirmationResponse`: a yes or no question with commands for each answer
- `AXSynthSnippetConfirmation`: yes and no buttons on the plugin's own snippet
- `AXPresentDisambiguation`, `AXPresentObjectDisambiguation`: a list of options to pick from
- `AXBuildButton`, `AXBuildTokenButton`, `AXSendRequestCommands`: buttons and commands that send a new request
- `AXSynthAppPunchOutWithURL`: opens a URL in an app

### ACE objects

- `AXAceObject`: an object with its properties set, nil if unsupported on the running iOS version
- `AXAceClass`, `AXAceMakeObject`, `AXCreateSAObject`
- `AXBuildUtterance`, `AXBuildUserUtterance`, `AXBuildAddViews`, `AXBuildRequestCompleted`, `AXGenerateAceId`, `AXDeepMutableCopy`

### Device commands

Commands for reading and changing device data.

- `AXSendCommand`: sends a command and returns the reply on the main thread, nil after the timeout
- `AXAceValue`, `AXAceClassName`, `AXReplyFailed`, `AXReplyIdentifier`: read a reply on any iOS version
- `AXDomainReference`, `AXDomainCreateCommand`, `AXDomainCommitCommand`, `AXDomainRetrieveCommand`, `AXDomainDeleteCommand`: the commands for saved objects
- `AXDomainSave`, `AXDomainExists`: save an object and check it still exists

### Strings and language

- `AXLocalizedString`: a key from the plugin's `<language>.lproj/Localizable.strings` in Siri's language
- `AXLocalizedSpokenString`: the `<key>.spoken` variant if present
- `AXLocalizedPluralString`: `<key>.one` or `<key>.other` by count, with the count passed last
- `AXLocalizedList`: a list joined for the language
- `AXPluginLanguage`, `AXPluginLocale`, `AXPluginLanguageChoice`

### Text

- `AXTextHasWord`, `AXTextHasPhrase`, `AXTextHasAnyPhrase`: whole-word matching
- `AXTextAfterPhrase`: the words after a phrase
- `AXRequestShownText`, `AXRequestShownSpan`: the request text as shown

### Device state

- `AXRequestLocation`, `AXLocationAuthorizationStatus`: current location
- `AXNetworkReachability`, `AXPerformNetworkOperation`: reachability and network requests with a timeout
- `AXDeviceIsLocked`, `AXWhenDeviceUnlocks`
- `AXAssistantData`: assistant data sent by the client
- `AXCurrentOSVersion`, `AXRunningOnOrAfterIOS`, `AXRunningBeforeIOS`

### Other

- `AXCompanionInstalled`, `AXLoadCompanion`: check for and load a tweak the plugin depends on, from `AXPluginMain`
- `AXPluginLog`, `AXPluginLogf`: logging, debug builds only

## Strings

Each language has a `<language>.lproj/Localizable.strings` with the same keys as `en.lproj`. The build checks every table with `tools/check-strings.py`.

## Building

Folders here with an `Info.plist` are built with the tweak by `build-plugins.sh`. Every `.m` is compiled, and an optional `frameworks.txt` lists extra frameworks, one per line.

Plugins outside this repository build like `example-plugin/`:

```sh
cd example-plugin
make package
```

This needs the iOS 6.0 SDK in Theos and produces an installable package.
