#ifndef ASSISTANTX_AX_APPLICATION_CATALOG_H
#define ASSISTANTX_AX_APPLICATION_CATALOG_H

#import <Foundation/Foundation.h>
#import "AXApplicationRequest.h"

extern NSString* const AXApplicationBundleIdentifierKey;
extern NSString* const AXApplicationDisplayNameKey;

NSArray* AXApplicationCatalog(void);

NSDictionary* AXApplicationWithBundleIdentifier(NSArray* catalog, NSString* bundleIdentifier);
NSArray* AXApplicationsMatchingName(NSArray* catalog, NSString* name, AXApplicationNameForm nameForm);

NSString* AXApplicationNameWords(NSString* value);

#endif
