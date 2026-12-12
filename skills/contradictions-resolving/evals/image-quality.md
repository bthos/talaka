# Eval — image quality vs page speed

_Hand-written eval for /contradictions-resolving. Run with `run-evals.sh`._

## Requirements

- States a physical contradiction in the form "X must be P and must be not-P" about the image — it must be large (sharp on big, dense screens) and must be small (fast first load on phones).
- Tries at least two different separations (for example in time and on condition) and says which opened.
- At least one concept separates in time: something small shown first, the full image later (a placeholder, a progressive format, lazy loading of off-screen images).
- At least one concept separates on condition: the image size depends on the device or the viewport (responsive images chosen by the browser, or resizing on demand at the edge).
- Marks choosing one compression level or one medium resolution for all as a compromise.

## Reference output

For people, never scored. Strong answers combine separation in time (a tiny blurred placeholder or progressive encoding, then the full image; lazy-loading what is off-screen) and on condition (srcset/sizes so the browser picks the size it needs; an image CDN resizing on request — #15, #3, #10). A single "medium" quality is the compromise.

## Input

<!-- tlk:input:begin -->
/contradictions-resolving "The product gallery: marketing wants 2400px photos because they look soft on large retina screens. Mobile Lighthouse scores dropped from 92 to 61 since we switched to them. We're debating which single resolution and JPEG quality to standardise on."
<!-- tlk:input:end -->
