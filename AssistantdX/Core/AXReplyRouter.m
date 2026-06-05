#import "AXReplyRouter.h"
#import <pthread.h>

#define AX_LOG(...) NSLog(@"[AX/ReplyRouter] " __VA_ARGS__)
#define AX_REPLY_MAX_HANDLERS 64
#define AX_REPLY_FAULT_LIMIT 3

typedef struct {
    AXReplyHandlerFn handler;
    void            *context;
    NSInteger        priority;
    char             label[48];
    uint32_t         token;
    uint32_t         faults;
} AXReplyEntry;

static AXReplyEntry     gEntries[AX_REPLY_MAX_HANDLERS];
static uint32_t         gNextToken = 1;        // 0 reserved as "none"
static pthread_mutex_t  gLock      = PTHREAD_MUTEX_INITIALIZER;

static int AXReplyFindByToken(AXReplyHandlerToken token) {
    if (token == 0) return -1;
    for (int i = 0; i < AX_REPLY_MAX_HANDLERS; i++) {
        if (gEntries[i].token == token) return i;
    }
    return -1;
}

AXReplyHandlerToken AXReplyRouterRegister(AXReplyHandlerFn handler,
                                          void *context,
                                          NSInteger priority,
                                          const char *label)
{
    if (!handler) return 0;

    pthread_mutex_lock(&gLock);

    int slot = -1;
    for (int i = 0; i < AX_REPLY_MAX_HANDLERS; i++) {
        if (gEntries[i].token == 0) { slot = i; break; }
    }
    if (slot < 0) {
        pthread_mutex_unlock(&gLock);
        AX_LOG(@"table full (%d handlers); rejecting registration for %s",
               AX_REPLY_MAX_HANDLERS, label ? label : "(unnamed)");
        return 0;
    }

    uint32_t token = gNextToken++;
    if (gNextToken == 0) gNextToken = 1;

    gEntries[slot].handler  = handler;
    gEntries[slot].context  = context;
    gEntries[slot].priority = priority;
    gEntries[slot].token    = token;
    gEntries[slot].faults   = 0;
    gEntries[slot].label[0]  = '\0';
    if (label) {
        strncpy(gEntries[slot].label, label, sizeof(gEntries[slot].label) - 1);
        gEntries[slot].label[sizeof(gEntries[slot].label) - 1] = '\0';
    }

    pthread_mutex_unlock(&gLock);
    AX_LOG(@"registered %s (priority=%ld, token=%u)",
           label ? label : "(unnamed)", (long)priority, token);
    return token;
}

void AXReplyRouterUnregister(AXReplyHandlerToken token) {
    pthread_mutex_lock(&gLock);
    int slot = AXReplyFindByToken(token);
    if (slot >= 0) {
        AX_LOG(@"unregistered %s (token=%u)",
               gEntries[slot].label[0] ? gEntries[slot].label : "(unnamed)",
               token);
        memset(&gEntries[slot], 0, sizeof(AXReplyEntry));
    }
    pthread_mutex_unlock(&gLock);
}

BOOL AXReplyRouterDispatch(id reply, id error, id command) {
    AXReplyEntry snapshot[AX_REPLY_MAX_HANDLERS];
    int n = 0;

    pthread_mutex_lock(&gLock);
    for (int i = 0; i < AX_REPLY_MAX_HANDLERS; i++) {
        if (gEntries[i].token != 0) snapshot[n++] = gEntries[i];
    }
    pthread_mutex_unlock(&gLock);

    for (int i = 1; i < n; i++) {
        AXReplyEntry key = snapshot[i];
        int j = i - 1;
        while (j >= 0 && snapshot[j].priority < key.priority) {
            snapshot[j + 1] = snapshot[j];
            j--;
        }
        snapshot[j + 1] = key;
    }

    for (int i = 0; i < n; i++) {
        BOOL claimed = NO;
        BOOL threw   = NO;
        @try {
            claimed = snapshot[i].handler(reply, error, command,
                                          snapshot[i].context);
        } @catch (NSException *e) {
            threw = YES;
            AX_LOG(@"handler %s threw: %@",
                   snapshot[i].label[0] ? snapshot[i].label : "(unnamed)",
                   e.reason);
        }

        if (threw) {
            pthread_mutex_lock(&gLock);
            int slot = AXReplyFindByToken(snapshot[i].token);
            if (slot >= 0 && ++gEntries[slot].faults >= AX_REPLY_FAULT_LIMIT) {
                AX_LOG(@"quarantining %s after %u faults",
                       gEntries[slot].label[0] ? gEntries[slot].label
                                                : "(unnamed)",
                       gEntries[slot].faults);
                memset(&gEntries[slot], 0, sizeof(AXReplyEntry));
            }
            pthread_mutex_unlock(&gLock);
            continue;
        }

        if (claimed) return YES;
    }
    return NO;
}
