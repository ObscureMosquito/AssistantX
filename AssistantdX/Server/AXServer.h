#ifndef ASSISTANTX_AX_SERVER_H
#define ASSISTANTX_AX_SERVER_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

void AXServerInstall(void);

void AXServerReceive(id aceObject);

BOOL AXServerSend(id aceObject);

void AXServerSendCommand(id command, NSTimeInterval timeout, void (^replyHandler)(id reply));

BOOL AXServerOwnsReply(NSString* refId);

void AXServerNote(id aceObject);

void AXServerAnswerRecognized(NSString* text, NSString* refId, NSSet* onlyPlugins, void (^done)(BOOL answered));

id AXServerLastRequestOrigin(NSTimeInterval* secondsSinceReceived);

NSDictionary* AXServerAssistantData(void);

NSString* AXServerLanguage(void);

#ifdef __cplusplus
}
#endif

#endif
