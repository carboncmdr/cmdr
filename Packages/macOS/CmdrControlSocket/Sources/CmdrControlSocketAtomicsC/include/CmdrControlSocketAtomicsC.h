#ifndef CMDR_CONTROL_SOCKET_ATOMICS_C_H
#define CMDR_CONTROL_SOCKET_ATOMICS_C_H

#include <stdint.h>
#include <stdatomic.h>

typedef struct {
    _Atomic(uintptr_t) value;
} CmdrControlSocketAtomicPointerStorage;

void CmdrControlSocketAtomicPointerInitialize(
    CmdrControlSocketAtomicPointerStorage *storage,
    uintptr_t initialValue
);
uintptr_t CmdrControlSocketAtomicPointerLoadAcquire(
    const CmdrControlSocketAtomicPointerStorage *storage
);
uintptr_t CmdrControlSocketAtomicPointerExchange(
    CmdrControlSocketAtomicPointerStorage *storage,
    uintptr_t value
);

typedef struct {
    _Atomic(uint64_t) value;
} CmdrControlSocketAtomicCounterStorage;

void CmdrControlSocketAtomicCounterInitialize(
    CmdrControlSocketAtomicCounterStorage *storage,
    uint64_t initialValue
);
uint64_t CmdrControlSocketAtomicCounterLoad(
    const CmdrControlSocketAtomicCounterStorage *storage
);
void CmdrControlSocketAtomicCounterIncrement(
    CmdrControlSocketAtomicCounterStorage *storage
);
void CmdrControlSocketAtomicCounterDecrement(
    CmdrControlSocketAtomicCounterStorage *storage
);

#endif
