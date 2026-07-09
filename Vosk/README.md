# Vosk engine artifacts (armv7-apple-ios6.0)

Prebuilt static libraries the AssistantdX tweak links for offline speech
recognition — the Vosk API over a Kaldi/OpenFst stack, plus the modern
LLVM-19 libc++/libc++abi it needs (the 2012 system C++ runtime on iOS 6
can't run Kaldi). This replaces the PocketSphinx tree that used to live
in `Voice Recognition/`.

```
include/vosk_api.h   the (pure C) API AXVosk.m calls
lib/libvosk.a        vosk-api sources (recognizer, model, grammar, ...)
lib/kaldi-*.a        the 17 Kaldi trees vosk needs
lib/libfst*.a        OpenFst + ngram & lookahead extensions
lib/libc++.a,        static LLVM-19 C++ runtime (3 old-iOS patches;
    libc++abi.a      see the build notes)
```

Everything was cross-compiled with stock Xcode clang + the theos
iPhoneOS6.0.sdk; the full recipe, patches, and the on-device
benchmark/accuracy results are in `New/axbench/BUILD-iOS6.md`
("As built" section). The build workspace (`New/vosk-ios6/`, gitignored)
regenerates all of these; this directory exists so the tweak builds
without it.

Two OpenFst patches matter at runtime: NGramFst honors mmap + aligned
files, and the model's graph FSTs were re-aligned so they map as clean,
evictable pages instead of ~45 MB of dirty heap.

## The model (not in git, not in the .deb)

`vosk-model-small-en-us-0.15` with re-aligned `graph/*.fst` (68 MB) is
deployed once to the device at:

    /Library/Application Support/AssistantX/vosk-model

A pristine copy lives in `New/vosk-ios6/vosk-model-small-en-us-0.15/`
(the `*_unaligned_orig.fst` files are the upstream originals). To deploy
to a new device:

    scp -Or New/vosk-ios6/vosk-model-small-en-us-0.15 \
        root@DEVICE:"/Library/Application Support/AssistantX/vosk-model"

Without the model, AXActiveRecognizer() fails the load gracefully and
Siri reports the installation problem.
