#import "AXLog.h"

#ifdef DEBUG

#import "AXSettings.h"

#include <stdio.h>
#include <sys/stat.h>
#include <time.h>
#include <sys/time.h>

#define AX_LOG_MAX_BYTES (1024 * 1024)

static dispatch_queue_t sLogQueue;
static FILE* sLogFile;
static NSString* sLogPath;
static BOOL sLogToFile;

static void AXLogOpen(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sLogQueue = dispatch_queue_create("com.skyglow.assistantx.log", DISPATCH_QUEUE_SERIAL);
        id on = [AXSettings() objectForKey:AX_SETTING_LOG_FILE];
        sLogToFile = [on respondsToSelector:@selector(boolValue)] && [on boolValue];
        if (!sLogToFile) {
            return;
        }

        [[NSFileManager defaultManager] createDirectoryAtPath:AX_LOG_DIRECTORY withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        sLogPath = [[AX_LOG_DIRECTORY stringByAppendingPathComponent:[[[NSProcessInfo processInfo] processName]
                                                                         stringByAppendingPathExtension:@"log"]] copy];
        sLogFile = fopen(sLogPath.fileSystemRepresentation, "a");
    });
}

void AXLogWrite(NSString* format, ...)
{
    va_list args;
    va_start(args, format);
    NSString* line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"%@", line);
    AXLogOpen();
    if (!sLogFile) {
        [line release];
        return;
    }

    struct timeval now;
    gettimeofday(&now, NULL);
    dispatch_async(sLogQueue, ^{
        struct tm parts;
        time_t seconds = now.tv_sec;
        localtime_r(&seconds, &parts);
        char stamp[40];
        strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M:%S", &parts);
        fprintf(sLogFile, "%s.%03d %s\n", stamp, (int)(now.tv_usec / 1000), line.UTF8String ?: "");
        fflush(sLogFile);
        if (ftell(sLogFile) > AX_LOG_MAX_BYTES) {
            fclose(sLogFile);
            NSString* old = [sLogPath stringByAppendingString:@".1"];
            rename(sLogPath.fileSystemRepresentation, old.fileSystemRepresentation);
            sLogFile = fopen(sLogPath.fileSystemRepresentation, "a");
        }

        [line release];
    });
}

#endif
