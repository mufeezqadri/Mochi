# Third-party notices

Mochi's optional Features (Synced Lyrics and Character Shadow Clones) adapt ideas and
code from [Glance for Mac](https://github.com/glanceformac/glance), which is MIT licensed. The
adapted pieces include `Sources/Mochi/Services/Media/LyricsService.swift`,
`Sources/Mochi/Services/CharacterCloneService.swift`, `Sources/MochiHook/` and
`scripts/install-claude-hooks.sh`. Glance's original copyright notice follows:

```
MIT License

Copyright (c) 2026 Glance for Mac contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Other components

- **Sparkle** (automatic updates): https://github.com/sparkle-project/Sparkle — BSD-3-Clause style
  licence, included with the framework in `Contents/Frameworks`.
- **mediaremote-adapter** (universal Now Playing): https://github.com/ungive/mediaremote-adapter —
  BSD 3-Clause, vendored unmodified in `Vendor/mediaremote-adapter`; its full licence is at
  `Contents/Resources/mediaremote-adapter/LICENSE` in the built app.
- **FreeFlow** (dictation): https://github.com/zachlatta/freeflow — MIT, Copyright (c) 2026
  Zach Latta. Its engine is vendored in `Vendor/freeflow` (see `Vendor/freeflow/README.md` for
  what is included); its full licence is at `Contents/Resources/freeflow/LICENSE` in the
  built app.

```
MIT License

Copyright (c) 2026 Zach Latta

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
