#ifndef ASSISTANTX_AX_APPLICATION_SYNTH_H
#define ASSISTANTX_AX_APPLICATION_SYNTH_H

#import <Foundation/Foundation.h>

id AXSynthApplicationLaunch(NSString* bundleIdentifier, NSString* refId);
id AXSynthApplicationPunchOut(NSString* bundleIdentifier, NSString* displayName, NSString* refId);
id AXSynthApplicationInfo(NSDictionary* application);
id AXBuildApplicationDisambiguation(NSArray* applications, NSString* refId);
NSString* AXApplicationBundleIdentifierFromResolution(NSString* text);

#endif
