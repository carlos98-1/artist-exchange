# Artist exchange

A pretend stock market where you trade shares in music artists with £10,000 of fake cash.
Starting prices come from real Spotify monthly listener counts (checked 12–13 December 2026);
everything after that is simulated.

It's an installable web app (PWA): plain HTML, CSS and JavaScript with no build step.
It works offline after the first visit and saves your game on the device.

## Files

| File | What it does |
|---|---|
| `index.html` | The whole game: markup, styles and script |
| `manifest.webmanifest` | App name, colours and icons, so browsers offer to install it |
| `sw.js` | Service worker: caches the app so it opens offline |
| `fonts/archivo-latin.woff2` | The Archivo font, stored locally (SIL Open Font License) |
| `icons/` | App icon as SVG, plus PNGs for Android, iOS and the browser tab |

## Run it locally

Service workers need a web server, so opening the file directly won't make it installable:

```sh
python3 -m http.server 8000
# then open http://localhost:8000
```

## Publish it

Upload the folder to any static host that serves HTTPS, such as GitHub Pages, Netlify or Cloudflare Pages.
All paths are relative, so it also works from a sub-folder like `https://you.github.io/artist-exchange/`.

## Install it

- **Android / Chrome / Edge:** use the **Install app** button at the bottom of the page, or the install icon in the address bar.
- **iPhone / iPad:** open it in Safari, tap **Share**, then **Add to Home Screen**.

## Updating

`index.html` is fetched fresh whenever you're online, so changes to it show up on the next launch.
If you change any other file (icons, font, manifest), also bump `VERSION` in `sw.js` so phones pick it up.
