#ifndef ASSISTANTX_AX_TIMER_REPLY_HANDLERS_H
#define ASSISTANTX_AX_TIMER_REPLY_HANDLERS_H

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Register the timer domain's reply handlers with AXReplyRouter
 * (three SATimerGet probes ahead of the translator fallback). Idempotent.
 */
void AXTimerInstallReplyHandlers(void);

#ifdef __cplusplus
}
#endif

#endif
