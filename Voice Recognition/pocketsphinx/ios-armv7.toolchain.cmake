set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_SYSTEM_PROCESSOR arm)

set(CMAKE_OSX_SYSROOT /Users/mauro/theos/sdks/iPhoneOS6.0.sdk)
set(CMAKE_OSX_ARCHITECTURES armv7)
set(CMAKE_OSX_DEPLOYMENT_TARGET 6.0)

# Force the modern Xcode clang as the compiler — the SDK is just headers/libs.
set(CMAKE_C_COMPILER /usr/bin/clang)
set(CMAKE_CXX_COMPILER /usr/bin/clang++)

# Belt-and-suspenders: make sure every translation unit gets the right arch + sysroot.
set(_IOS_FLAGS "-arch armv7 -miphoneos-version-min=6.0 -isysroot ${CMAKE_OSX_SYSROOT}")
set(CMAKE_C_FLAGS_INIT   "${_IOS_FLAGS}")
set(CMAKE_CXX_FLAGS_INIT "${_IOS_FLAGS}")
set(CMAKE_EXE_LINKER_FLAGS_INIT "${_IOS_FLAGS}")

# Only look in the iOS SDK for libs/headers, never the host.
set(CMAKE_FIND_ROOT_PATH ${CMAKE_OSX_SYSROOT})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)