#import <Foundation/Foundation.h>

@class SFHTTPServer;

@protocol SFHTTPServerDelegate <NSObject>

/* Receives status lines for requests, failures, and completed uploads. */
- (void)httpServer:(SFHTTPServer *)server didLog:(NSString *)message;

@optional

/* Receives upload progress as a 0.0 to 1.0 fraction. */
- (void)httpServer:(SFHTTPServer *)server didUpdateUploadProgress:(float)progress;
@end

@interface SFHTTPServer : NSObject

/* Binds a simple upload server in the requested directory, trying subsequent ports if needed. */
- (BOOL)startInDirectory:(NSString *)dir
               startPort:(uint16_t)port
                delegate:(id<SFHTTPServerDelegate>)del;

/* Stops accepting new connections and closes the listening socket. */
- (void)stop;

/* The port currently bound by the server, or 0 when stopped. */
@property (nonatomic, readonly) uint16_t boundPort;

/* Returns the first non-loopback IPv4 address for the current device. */
+ (NSString *)localIPAddress;

@end
