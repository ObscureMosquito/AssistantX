#ifndef ASSISTANTX_AX_REPLY_ROUTER_H
#define ASSISTANTX_AX_REPLY_ROUTER_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * A reply handler. Returns YES if it claimed the reply (router stops),
 * NO to pass. `reply` is the *Completed/SACommandFailed AceObject (may be
 * nil), `command` the original injected action. Handlers must gate on the
 * command class themselves -- every reply is offered to every handler.
 */
typedef BOOL (*AXReplyHandlerFn)(id reply, id error, id command, void *context);

/** Opaque registration handle; 0 means "failed / not registered". */
typedef uint32_t AXReplyHandlerToken;

/**
 * Register a handler. Higher priority is offered the reply first; ties
 * resolve in registration order. `label` (borrowed, may be NULL) is used
 * only in logs. Returns a token, or 0 if the table is full.
 */
AXReplyHandlerToken AXReplyRouterRegister(AXReplyHandlerFn handler,
                                          void *context,
                                          NSInteger priority,
                                          const char *label);

/** Remove a handler. No-op for 0 or a stale token. */
void AXReplyRouterUnregister(AXReplyHandlerToken token);

/**
 * Offer a reply to the handlers in priority order. YES if one claimed it.
 */
BOOL AXReplyRouterDispatch(id reply, id error, id command);

#ifdef __cplusplus
}
#endif

#endif
