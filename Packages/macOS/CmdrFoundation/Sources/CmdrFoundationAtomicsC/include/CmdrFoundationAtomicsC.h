#ifndef CMDR_FOUNDATION_ATOMICS_C_H
#define CMDR_FOUNDATION_ATOMICS_C_H

#include <stdbool.h>
#include <stdint.h>
#include <stdatomic.h>

typedef struct {
    atomic_bool value;
} CmdrAtomicBooleanStorage;

void CmdrAtomicBooleanInitialize(CmdrAtomicBooleanStorage *storage, bool initialValue);
bool CmdrAtomicBooleanLoadRelaxed(const CmdrAtomicBooleanStorage *storage);
bool CmdrAtomicBooleanLoadAcquire(const CmdrAtomicBooleanStorage *storage);
void CmdrAtomicBooleanStoreRelease(CmdrAtomicBooleanStorage *storage, bool value);
bool CmdrAtomicBooleanCompareExchange(
    CmdrAtomicBooleanStorage *storage,
    bool expected,
    bool desired
);

typedef struct {
    _Atomic(uint64_t) value;
} CmdrAtomicUInt64Storage;

void CmdrAtomicUInt64Initialize(CmdrAtomicUInt64Storage *storage, uint64_t initialValue);
uint64_t CmdrAtomicUInt64LoadRelaxed(const CmdrAtomicUInt64Storage *storage);
void CmdrAtomicUInt64StoreRelaxed(CmdrAtomicUInt64Storage *storage, uint64_t value);
uint64_t CmdrAtomicUInt64IncrementRelaxed(CmdrAtomicUInt64Storage *storage);
uint64_t CmdrAtomicUInt64AdvanceRelaxed(CmdrAtomicUInt64Storage *storage);
bool CmdrAtomicUInt64IncrementIfBelow(
    CmdrAtomicUInt64Storage *storage,
    uint64_t upperBound
);
bool CmdrAtomicUInt64DecrementIfPositive(CmdrAtomicUInt64Storage *storage);

#endif
