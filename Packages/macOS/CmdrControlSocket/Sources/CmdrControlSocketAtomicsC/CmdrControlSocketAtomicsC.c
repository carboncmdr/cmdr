#include "CmdrControlSocketAtomicsC.h"

void CmdrControlSocketAtomicPointerInitialize(
    CmdrControlSocketAtomicPointerStorage *storage,
    uintptr_t initialValue
) {
    atomic_init(&storage->value, initialValue);
}

uintptr_t CmdrControlSocketAtomicPointerLoadAcquire(
    const CmdrControlSocketAtomicPointerStorage *storage
) {
    return atomic_load_explicit(&storage->value, memory_order_seq_cst);
}

uintptr_t CmdrControlSocketAtomicPointerExchange(
    CmdrControlSocketAtomicPointerStorage *storage,
    uintptr_t value
) {
    return atomic_exchange_explicit(&storage->value, value, memory_order_seq_cst);
}

void CmdrControlSocketAtomicCounterInitialize(
    CmdrControlSocketAtomicCounterStorage *storage,
    uint64_t initialValue
) {
    atomic_init(&storage->value, initialValue);
}

uint64_t CmdrControlSocketAtomicCounterLoad(
    const CmdrControlSocketAtomicCounterStorage *storage
) {
    return atomic_load_explicit(&storage->value, memory_order_seq_cst);
}

void CmdrControlSocketAtomicCounterIncrement(
    CmdrControlSocketAtomicCounterStorage *storage
) {
    atomic_fetch_add_explicit(&storage->value, 1, memory_order_seq_cst);
}

void CmdrControlSocketAtomicCounterDecrement(
    CmdrControlSocketAtomicCounterStorage *storage
) {
    atomic_fetch_sub_explicit(&storage->value, 1, memory_order_seq_cst);
}
