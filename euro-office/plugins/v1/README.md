# Plugin bootstrap files (v1)

Document Server plugins load their bootstrap script from the plugin directory:
Twake Scribe's page loads `../v1/plugins.js`. Euro-Office's community image ships an
empty plugin directory, so the `euro-office` image of this repository adds this
folder next to Twake Scribe.

- **Source:** [Euro-Office/plugins](https://github.com/Euro-Office/plugins), folder
  `sdkjs-plugins/v1/`.
- **Commit:** [`66d84742ffd25c98a2bf1f4eaa9987c7ddbdd212`](https://github.com/Euro-Office/plugins/tree/66d84742ffd25c98a2bf1f4eaa9987c7ddbdd212/sdkjs-plugins/v1).
- **License:** Apache-2.0, in `LICENSE`, the license at the root of that repository.
- **Third-party notices:** `3rd-Party.txt`, for perfect-scrollbar 1.4.0 (modified),
  under MIT.

`plugins.js`, `plugins-ui.js`, `plugins.css` and `3rd-Party.txt` are copied
unchanged, with their copyright headers. `LICENSE` is copied unchanged from the root
of the repository, which has no NOTICE file. The other files of the upstream folder,
development builds and type definitions, are left out.

The image serves this folder, this README included, at `/sdkjs-plugins/v1/`.

## Update

Copy the four files from a newer commit of Euro-Office/plugins, and `LICENSE` from
its root, then change the commit above. The smoke test of the image checks that it
serves them unchanged.
