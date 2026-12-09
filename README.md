# BarefootJS Cro::WebApp::Template adapter

An experimental BarefootJS `TemplateAdapter` that emits `.crotmp` files and the normal BarefootJS client bundle. The companion Raku module evaluates initial props, local constants, signals and memos, then calls Cro's `render-template`. Server rendering runs entirely in Raku.

```sh
bun install
bun run build:example
docker build -t barefootjs-cro .
docker run --rm -v "$PWD:/app" barefootjs-cro raku examples/render.raku
docker run --rm -p 3000:3000 -v "$PWD:/app" barefootjs-cro raku examples/server.raku
```

In a Cro route, pass the generated template and JSON manifest to `render-barefoot`, or pass the result to Cro's `content 'text/html', ...`. The example build bundles the BarefootJS runtime into `examples/generated/public/Counter.client.js`; the example server serves it as `/Counter.client.js`.

Current support includes nested components with props and JSX children (including loop rows and forwarding), JSX element props, prop and attribute spreads, local constants, conditional returns, initial memos, template attributes, boolean attributes, raw text in `<style>` / `<script>` / `<textarea>`, `.map()` with an index, filtered and sorted loops, value-declaration loop preambles, destructured loop rows, simple nested `flatMap` loops, object entry iteration, context providers, and common array and string expressions including `flat` and `reduce`. CI compares initial HTML against 177 official BarefootJS fixtures in Linux Docker, then checks browser hydration for the example counter.

This is not yet equivalent to the official Mojo/ERB adapters. Imperative loop preambles, complex `flatMap` callback bodies, and other IR forms remain unsupported. The conformance comparison checks initial HTML only; interaction coverage is limited to the example counter. Unsupported compiler expressions fail explicitly; some accepted expressions can still fail during Raku rendering.

To run the pinned upstream comparison locally, install dependencies in a checkout of BarefootJS at `e297bef03c52fc37e1707a4c06604c29cde64cd6`, use bun 1.4 or newer (bun 1.3 does not link `@barefootjs/jsx`, so the client build fails), build `@barefootjs/client` with `bun run --filter @barefootjs/client build`, build this repository's Docker image, then run `bun scripts/compare-upstream.ts PATH_TO_BAREFOOTJS FIXTURE_ID...`.

See the [BarefootJS custom adapter guide](https://github.com/piconic-ai/barefootjs/blob/main/docs/core/adapters/custom-adapter.md) and [Cro template syntax](https://cro.raku.org/docs/reference/cro-webapp-template-syntax).
