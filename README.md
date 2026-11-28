![ntop][ntop_logo]
# nEdge Lite
This repository contains open source components and extensions for nEdge Lite

Here you can find:
* Add-on, extensions and scripts
* Code examples of applications that can interact with nEdge Lite

Enjoy!

[ntop_logo]: https://www.ntop.org/wp-content/uploads/2025/06/ntop-logo.png

### Documentation

If you want to learn more about nEdge Lite please visit the [User's Guide](https://www.ntop.org/guides/nedgelite/).

### Building the User's Guide

The nEdge Lite User's Guide is a [VitePress](https://vitepress.dev) project in `doc/` (Markdown pages, same
URLs as the old Sphinx guide: `/guides/nedgelite/<page>.html`). Requires Node 18+ and `make`.

```
cd doc
make dist                 # build the static site into doc/dist (runs npm install if needed)
make serve                # build, then serve it at http://localhost:4173/guides/nedgelite/   (PORT=8080 make serve)
npm run dev               # live reload while editing: http://localhost:5173/guides/nedgelite/
```

The pages are the `.md` files of `doc/`, the sidebar is `doc/.vitepress/nav.json`.
