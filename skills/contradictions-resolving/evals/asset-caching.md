# Eval — static asset caching

_Hand-written eval for /contradictions-resolving. Run with `run-evals.sh`._

## Requirements

- States a physical contradiction about the cached asset or its cache lifetime — it must be cached for a long time (speed) and must not be (users must get the new version right after a deploy).
- Writes an ideal final result in which the asset or its reference itself makes stale copies harmless, without a new component.
- At least one concept makes the asset's name or URL depend on its content (a content hash or version in the file name), so that a changed file is a different key — separation on condition, where the condition is the content.
- Marks choosing a shorter cache lifetime (max-age / TTL) as a compromise and does not recommend it as the inventive result.
- Names the secondary problem of the recommended concept (for example, the HTML that references the assets must itself not be cached long).

## Reference output

For people, never scored. The classic inventive answer: content-hashed file names with an immutable, year-long cache, and a short-lived or revalidated HTML entry point that references them (separation on condition and between levels; resource: the content itself as its own key; #28, #6). TTL tuning is the compromise; a CDN purge on deploy is a weaker non-compromise that adds a step.

## Input

<!-- tlk:input:begin -->
/contradictions-resolving "Our JS and CSS bundles are served through a CDN. With a long cache lifetime, users keep running the old frontend for hours after a deploy and hit API errors. With a short one, page loads get noticeably slower and the CDN bill goes up. We're trying to pick a max-age."
<!-- tlk:input:end -->
