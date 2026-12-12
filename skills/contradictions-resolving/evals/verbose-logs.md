# Eval — verbose logs

_Hand-written eval for /contradictions-resolving. Run with `run-evals.sh`._

## Requirements

- States a physical contradiction in the form "X must be P and must be not-P" — the logs must be detailed (to debug rare production failures) and must not be (storage cost and write overhead).
- Tries separation in time or on condition explicitly, not only one separation.
- At least one concept keeps detailed records only in memory (for example a ring buffer per request or per process) and writes them out only when a failure or anomaly happens — or an equivalent "flight recorder" / tail-based approach.
- Marks lowering the log level, or a fixed sampling rate, as a compromise and does not recommend it as the inventive result.
- Every recommended concept names the secondary problem it creates (for example, losing the buffer on a crash).

## Reference output

For people, never scored. The known inventive answer is the flight recorder: debug-level events go into a bounded in-memory ring buffer (#14, #34) and are flushed only when the request fails or a trigger fires (separation in time / on condition, #22 the error is the signal). Tail-based trace sampling is the same idea across services. Secondary problem: a hard crash loses the buffer — answered by flushing on fatal signals or a crash-safe mmap.

## Input

<!-- tlk:input:begin -->
/contradictions-resolving "We can't debug the intermittent payment failures in production — at INFO level the logs don't show what happened. Turning on DEBUG everywhere would multiply our log bill by about 40 and add measurable latency. Ops proposes DEBUG for 1% of requests, but the failure rate is 0.05% so we'd almost never catch one."
<!-- tlk:input:end -->
