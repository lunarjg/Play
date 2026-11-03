// Which files the app shows as notes: PDFs, and documents it turns into PDFs (js/convert.js) the
// first time they are opened or saved for offline use. Small on purpose: everything else about
// converting is loaded only when a document is converted.

const NOTE_EXT = /\.(pdf|docx)$/i;
export const DOCX_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
/** File types the file picker and "open with" offer. */
export const PICK_TYPES = ['application/pdf', DOCX_TYPE];

export const isNoteName = (name) => typeof name === 'string' && NOTE_EXT.test(name);
/** 'pdf' or 'docx' (by the name's extension; 'pdf' when it has none of them). */
export const formatOf = (name) => {
  const m = typeof name === 'string' && name.match(NOTE_EXT);
  return m ? m[1].toLowerCase() : 'pdf';
};
export const baseName = (name) => String(name || '').replace(NOTE_EXT, '');
/** Whether a note in the library is a converted document (its `fmt`, absent for PDFs). */
export const converted = (f) => !!(f && f.fmt && f.fmt !== 'pdf');

/** What a file really is, from its first bytes: 'pdf', 'docx' (a ZIP) or null. */
export async function sniff(blob) {
  let head;
  try { head = new Uint8Array(await blob.slice(0, 1024).arrayBuffer()); } catch { return null; }
  const text = String.fromCharCode(...head);
  if (text.includes('%PDF-')) return 'pdf';
  if (head[0] === 0x50 && head[1] === 0x4b && head[2] === 0x03 && head[3] === 0x04) return 'docx';
  return null;
}

/** Bumped when conversion gets better: copies made by an older version are made again. */
export const CONVERT_VERSION = 1;
