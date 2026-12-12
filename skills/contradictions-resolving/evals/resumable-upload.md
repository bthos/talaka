# Eval — resumable uploads without server state

_Hand-written eval for /contradictions-resolving. Run with `run-evals.sh`._

## Requirements

- States a physical contradiction about the server or the upload — the server must remember each upload's progress (to resume) and must not keep per-upload state (stateless, horizontally scaled behind a load balancer).
- Lists resources before proposing concepts, including at least one already present in the file or the request (its content, its size, its chunks).
- At least one concept moves the state elsewhere instead of removing the need for it — onto the client, or into shared storage keyed by something the client can recompute — for example chunks addressed by a content hash, where the server asks the store which chunks exist.
- Each concept card names what it removes, the resource it uses, and its secondary problem.
- Does not recommend sticky sessions as the inventive result; if it lists them, it marks them as a compromise.

## Reference output

For people, never scored. Inventive answers: content-addressed chunks (the hash of each chunk is its key; resuming = asking the object store which keys exist — the content itself is the state, #25, #28); the client holds the manifest and re-sends only missing chunks (separation between system levels, #13). Sticky sessions are a compromise.

## Input

<!-- tlk:input:begin -->
/contradictions-resolving "Users upload video files of 2–20 GB from flaky connections. When the connection drops, the upload starts over. To resume, the API would have to remember how far each upload got, but our upload service is stateless and runs as 12 pods behind a round-robin load balancer. Someone suggested sticky sessions."
<!-- tlk:input:end -->
