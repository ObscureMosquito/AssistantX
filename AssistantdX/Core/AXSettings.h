#ifndef ASSISTANTX_AX_SETTINGS_H
#define ASSISTANTX_AX_SETTINGS_H

#import <Foundation/Foundation.h>

#define AX_SETTINGS_PATH @"/var/mobile/Library/Preferences/com.skyglow.assistantx.plist"

#define AX_SETTING_SERVER_ADDRESS @"ServerAddress"
#define AX_SETTING_LOCAL_MODE @"LocalMode"
#define AX_SETTING_SERVER_RECOGNITION @"ServerRecognition"
#define AX_SETTING_ANSWER_LOCALLY @"PluginsAnswerLocally"
#define AX_SETTING_LOG_FILE @"LogToFile"
#define AX_SETTING_PLUGINS_ENABLED @"PluginsEnabled"
#define AX_SETTING_SAVE_RECORDINGS @"SaveRecordings"
#define AX_RECORDINGS_PATH @"/var/mobile/Library/Caches/AssistantX/Recordings"

#define AX_LOCAL_MODE_ALWAYS @"always"
#define AX_LOCAL_MODE_FAILS @"fails"
#define AX_LOCAL_MODE_OFFLINE @"offline"
#define AX_LOCAL_MODE_NEVER @"never"

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, AXLocalMode) {
    AXLocalModeAlways = 0,
    AXLocalModeWhenServerFails,
    AXLocalModeWhenOffline,
    AXLocalModeNever,
};

NSDictionary* AXSettings(void);

AXLocalMode AXSettingsLocalMode(void);

NSString* AXSettingsServerURL(void);

BOOL AXSettingsSaveRecordings(void);

BOOL AXSettingsServerRecognition(void);

NSString* AXSiriLanguageSetting(void);

NSString* AXSiriLanguageSettingIfSet(void);

#define AX_SIRI_LANGUAGE_FILES                                                                                         \
    {"/var/mobile/Library/Preferences/com.apple.assistant.backedup.plist",                                             \
     "/var/mobile/Library/Preferences/com.apple.assistant.plist"}

#ifdef __cplusplus
}
#endif

#endif
