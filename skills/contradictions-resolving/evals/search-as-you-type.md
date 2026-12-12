# Eval — search as you type

_Hand-written eval for /contradictions-resolving. Run with `run-evals.sh`._

## Requirements

- States a physical contradiction in the form "X must be P and must be not-P" — for example, the search must query on every keystroke (fresh results) and must not query on every keystroke (backend load).
- States an ideal final result before proposing concepts.
- Marks tuning the debounce delay, or a minimum query length, as a compromise and does not recommend it as the inventive result.
- At least one concept uses a resource already present — such as the results of the previous query (the result for "cat" contains the candidates for "cats"), filtered on the client without a new request.
- Proposes at least five concepts drawn from at least three different separations or principles.
- Does not decide for the worker: it recommends one or two concepts and names who chooses.

## Reference output

For people, never scored. Strong answers: the server returns a ranked superset for a prefix and the client narrows it locally for further keystrokes, querying again only when the local set can no longer answer (separation on condition, #16 excessive action, resource: the previous response); prefix-keyed caching at the edge (#10); request coalescing and cancellation of superseded requests (#5, #34). Debounce tuning is the compromise.

## Input

<!-- tlk:input:begin -->
/contradictions-resolving "Search-as-you-type in our product catalogue. Product wants results to update on every keystroke. The search service can't take a request per keystroke at peak — p95 latency triples. The team is arguing about the debounce: 150 ms feels laggy, 400 ms still overloads the service at peak."
<!-- tlk:input:end -->
