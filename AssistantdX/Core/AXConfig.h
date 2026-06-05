#ifndef ASSISTANTX_AX_CONFIG_H
#define ASSISTANTX_AX_CONFIG_H

#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * YES -> full offline (stub the network connection, recognize and
 * synthesize locally). NO -> hybrid: Apple responds but we rewrite the
 * recognized text with PocketSphinx's hypothesis.
 */
extern const BOOL kAXOfflineMode;

#ifdef __cplusplus
}
#endif

#endif
