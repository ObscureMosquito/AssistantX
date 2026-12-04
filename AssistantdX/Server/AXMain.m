#import <Foundation/Foundation.h>
#import "AXLog.h"

#import "AXInject.h"
#import "AXPersonality.h"
#import "AXPlatform.h"
#import "AXRecognizer.h"
#import "AXServer.h"
#import "AXSettings.h"
#import "AXTransport.h"
#import "../Plugin/AXPluginLoader.h"

__attribute__((constructor)) static void AXMain(void)
{
    @autoreleasepool {
        AXPlatformInstallCompatibility();
        AXLocalMode mode = AXSettingsLocalMode();
        AXTransportInstall(mode);
        if (mode == AXLocalModeNever) {
            AXLogWrite(@"[AX/Main] built-in server off (Siri uses its own server only)");
            return;
        }

        AXInjectInstall();
        AXServerInstall();
        AXPersonalityInstall();
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            [AXActiveRecognizer() loadLanguage:AXServerLanguage()];
        });
        AXPluginLoaderLoadAllAsync(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
        AXLogWrite(@"[AX/Main] built-in server initialized in assistantd");
    }
}
