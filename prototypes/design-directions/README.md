# NOW visual directions (prototype)

A design exploration for DES-01, built on 2026-10-15. **Nothing here is decided.** It is not app code.

Four directions, each with its own layout, photo treatment, pins, verdict badges and voice:
- **A · Electric Lagos:** Lagos after dark, dark-first, glowing photo pins.
- **B · Tropical Editorial:** a fashion-magazine Lagos, arch-framed photos, Bodoni italic.
- **C · Group Chat:** stickers, chunky lowercase type, speech-bubble opinions.
- **D · Street Archive:** grainy full-bleed photos, contact sheets, a printed map with numbered markers.

Each shows the same seven screens: map, place, Following feed, "Where was this?", create a post, profile, saved. There is also a "One screen, four ways" view and a light and dark version of every phone.

## Open it
Any browser can open `index.html` from a local web server:

```
python -m http.server 8977 --bind 127.0.0.1
```

Then go to http://127.0.0.1:8977/. Fonts load from Google Fonts, so it needs a connection.

## Limits
- Photos are illustrations drawn in SVG; places, people and posts are examples.
- The page loads 8 font families to compare them; the app would ship 2.
- Plain HTML, not React Native: it shows look and feel, not the final components.
