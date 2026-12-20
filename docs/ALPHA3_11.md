# v0.1-alpha.3.11 — Bare-Metal CPU Worker Pool

Alpha.3.11 turns the already-online APs into reusable CRN CPU workers.

## Reused upstream shape

The scheduling substrate is deliberately adapted from the pinned
`alesha-pro/llm.asm@80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`
`02-baremetal-os/smp.asm`: generation counter, per-worker 64-byte completion
slots, BSP participation, and `lock xadd` dynamic chunk claiming. The model-
specific matmul callbacks are not imported.

## CRN adaptation

Each generation reserves one mandatory 64-item chunk per online CPU. This
ensures every AP executes real work in the smoke test. Remaining chunks are
claimed dynamically from a shared counter, so slower cores naturally perform
fewer extra chunks. Each worker stores a private wrapping-sum partial and chunk
count, then publishes the generation number. The BSP waits for all participating
workers, reduces the partials, and returns the deterministic stage result.

The Rust bridge exports the pure integer range kernel and the reducer-backed
Execution calls the assembly pool only in the freestanding build. Host unit
tests use the same range kernel serially, preserving deterministic reference
coverage without requiring APs.

## Expected QEMU smoke

With `-smp 4` and 4096 work items:

- workers used: 4
- total chunks: 64
- result: `0x7B099F04A36478DD`
- execution state: Completed (9)
- epoch: 1 after remote rejection -> SELF fallback
- reserved/active slots after commit: 0/0
