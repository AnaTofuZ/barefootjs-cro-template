# BarefootJS Cro::WebApp::Template adapter

An experimental BarefootJS `TemplateAdapter` that emits `.crotmp` files and the normal BarefootJS client bundle. The companion Raku module supplies prop defaults, initial signal values, a scope ID and serialized hydration props before calling Cro's `render-template`.

```sh
bun install
bun run build:example
docker build -t barefootjs-cro .
docker run --rm -v "$PWD:/app" barefootjs-cro raku examples/render.raku
docker run --rm -p 3000:3000 -v "$PWD:/app" barefootjs-cro raku examples/server.raku
```

In a Cro route, pass the generated template and JSON manifest to `render-barefoot`, or pass the result to Cro's `content 'text/html', ...`. The example build bundles the BarefootJS runtime into `examples/generated/public/Counter.client.js`; the example server serves it as `/Counter.client.js`.

Current support: literal and prop-seeded signal defaults, text and simple property reads, simple truthy conditionals, `.map()` over a prop array, ordinary HTML attributes, and hydration markers. Unsupported IR or expression forms fail during compilation. Nested components, spreads, memos, advanced expressions, raw text hosts, and streaming need further work before this can be treated as a general purpose adapter. See [BarefootJS custom adapter guide](https://github.com/piconic-ai/barefootjs/blob/main/docs/core/adapters/custom-adapter.md) and [Cro template syntax](https://cro.raku.org/docs/reference/cro-webapp-template-syntax).
