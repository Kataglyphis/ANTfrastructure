<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The web shell

What the family's web pages outside the docs sites share: the brand sheet, the sky compass, and for a
Flutter app the start screen and the cookie notice. OmniAccelerANT, jotrockenmitlocken and OxidANT's
WebGPU demo copy these files. Each declares its copies in its `.antfrastructure-shared.manifest`, so
`sync-shared-config.sh --check` (the `shared-config` lint gate) fails on any drift. To change one, edit it
here and run `sync-shared-config.sh --repo-root <app> --write` in each app
([`shared/config/README.md`](../config/README.md)).

| File | Does |
| --- | --- |
| `css/brand.css` | The brand's colours as roles such as `--kg-panel`, the button, the sky compass and the start screen. DocumANTation's file |
| `javascript/sky-compass.js` | Draws `<kg-sky>`. DocumANTation's file |
| `css/cookie.css` | The notice: a card in the corner, as wide as a phone's screen allows |
| `javascript/utils.js` | `setMessage`: German text for `de*`, French for `fr*`, English otherwise |
| `javascript/cookies.js` | Shows the notice until its button sets `cookie-consent=true` for 400 days (`Max-Age`, `path=/`); `Secure` only on https, since a plain-http LAN page drops a Secure cookie |
| `javascript/init.js` | Fills both messages. It is a file, so the page needs no inline script |
| `javascript/ort-web-loader.mjs` | Picks the staged ORT Web build a browser can run, checks and loads that build's files only, and returns its provenance. An ES module for the worker that runs ORT, not part of the shell: [docs-sites.md § Loading ORT Web in an app](../../docs/docs-sites.md#loading-ort-web-in-an-app) |
| `javascript/ort-web-generate.mjs` | Generates text with a GenAI model on ORT Web, in the same worker: [docs-sites.md § Generating text with ORT Web](../../docs/docs-sites.md#generating-text-with-ort-web) |
| `javascript/web-engines.mjs` | Runs one model on the engine a visitor picks: ONNX Runtime Web, OpenCV.js, LiteRT.js, IREE, ExecuTorch or TVM. It imports the loader above: [web-ai-runtimes.md § Choosing an engine in an app](../../docs/web-ai-runtimes.md#choosing-an-engine-in-an-app) |
| `javascript/endpoint-generate.mjs` | Gives the same answers from an OpenAI-compatible endpoint: [docs-sites.md § Generating text over an endpoint](../../docs/docs-sites.md#generating-text-over-an-endpoint) |

## The theme's two files

DocumANTation owns `brand.css` and `sky-compass.js`
([how to use them](https://github.com/Kataglyphis/DocumANTation/blob/develop/style/README.md#a-website-that-is-not-sphinx)).
They are copied here because an app checks out this repository without its submodules. The docs type
check in CI compares them with the pinned theme. After the pin moved, refresh them:

```bash
bash shared/config/sync-shared-config.sh --repo-root . --manifest shared/web/theme.manifest --write
```

## The 404 page

`docs-site.sh stage` writes `brand.css` and `sky-compass.js` into the docs sites' 404 page
(`linux/webserver/templates/docs-site-404.html`). A server shows that page at any depth, so no link to
a stylesheet would hold.

## What a Flutter app's page carries

Besides its own title, metadata and CSP:

```html
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<link rel="stylesheet" href="css/brand.css">
<link rel="stylesheet" href="css/cookie.css">
...
<section id="cookie-notice" aria-label="Cookies">
    <div id="message"></div>
    <button id="cookie-consent" class="kg-button kg-button--primary">Okay</button>
</section>
<div class="loading kg-boot">
    <kg-sky azimuth="-60" elevation="25"></kg-sky>
    <div id="loading-message" role="status"></div>
</div>
<script src="javascript/sky-compass.js"></script>
<script src="javascript/utils.js"></script>
<script src="javascript/cookies.js"></script>
<script src="javascript/init.js"></script>
<script src="flutter_bootstrap.js" async></script>
```

The `color-scheme` tag lets both parts follow the browser's light or dark mode. Without the viewport tag a
phone lays the start screen out 980 px wide.

The app removes the start screen itself. ANThology's `KataglyphisAppShell` calls `dismissBootOverlay()`
(`lib/Boot/boot_overlay.dart`) once it has drawn a page. The call adds `.fade-out` and removes `.loading` 500 ms
later. A JavaScript timer could not know when Flutter is ready, and on a slow link it removed the screen too early.
`flutter_integration_smoke_test.sh` checks this markup and that each file is served.
