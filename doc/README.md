# nEdge Lite documentation

The nEdge Lite User's Guide is a [VitePress](https://vitepress.dev) project in `doc/` (Markdown pages, same
URLs as the old Sphinx guide: `/guides/nedgelite/<page>.html`). Requires Node 18+ and `make`.

```
cd doc
./serve.sh                # build if needed, serve on every address: http://<host>:4173/guides/nedgelite/   (./serve.sh 8080)
./serve.sh --dev          # same, with live reload while editing
make dist                 # build the static site into doc/dist (runs npm install if needed)
make serve                # build, then serve it at http://localhost:4173/guides/nedgelite/   (PORT=8080 make serve)
npm run dev               # live reload while editing: http://localhost:5173/guides/nedgelite/
```

The pages are the `.md` files of `doc/`, the sidebar is `doc/.vitepress/nav.json`.

