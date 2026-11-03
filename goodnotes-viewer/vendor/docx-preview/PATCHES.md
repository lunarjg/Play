# docx-preview 0.4.1 — changes made for Note Viewer

Source: https://github.com/VolodymyrBaydalka/docxjs (npm `docx-preview@0.4.1`, `dist/docx-preview.mjs`),
Apache License 2.0 (see LICENSE). Changes:

1. JSZip is imported from `../jszip/jszip.mjs` (no bundler).
2. Tab stops are measured right after rendering (0 ms instead of 500 ms), so the app can lay out
   pages as soon as rendering ends.
3. `renderHeaderFooter` renders every header/footer variant that can appear in a section (first
   page, even pages, default), each marked `data-nv-hf="<type>"`, and marks the page element with
   `data-nv-first` when it starts a section. `js/convert.js` breaks the text into pages itself and
   picks the right variant for each page.
4. The source map comment is removed.
