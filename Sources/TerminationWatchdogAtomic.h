#ifndef CMDR_TERMINATION_WATCHDOG_ATOMIC_H
#define CMDR_TERMINATION_WATCHDOG_ATOMIC_H

#include <stdbool.h>
#include <stdatomic.h>

typedef struct {
    atomic_bool isArmed;
} CMDRTerminationWatchdogLatch;

CMDRTerminationWatchdogLatch CMDRTerminationWatchdogLatchMake(void);
bool CMDRTerminationWatchdogLatchClaim(CMDRTerminationWatchdogLatch *latch);

#endif
