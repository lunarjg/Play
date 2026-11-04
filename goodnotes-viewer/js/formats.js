// Which files the app shows as notes: PDFs, and documents it turns into PDFs (js/convert.js) the
// first time they are opened or saved for offline use. Small on purpose: everything else about
// converting is loaded only when a document is converted.

const NOTE_EXT = /\.(pdf|docx|hwpx)$/i;
export const DOCX_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
/** Hangul HWPX: what clouds and other apps call it. */
export const HWPX_TYPES = ['application/hwp+zip', 'application/haansofthwpx', 'application/vnd.hancom.hwpx'];
/** File types the file picker and "open with" offer. */
export const PICK_TYPES = ['application/pdf', DOCX_TYPE, ...HWPX_TYPES];

export const isNoteName = (name) => typeof name === 'string' && NOTE_EXT.test(name);
/** 'pdf', 'docx' or 'hwpx' (by the name's extension; 'pdf' when it has none of them). */
export const formatOf = (name) => {
  const m = typeof name === 'string' && name.match(NOTE_EXT);
  return m ? m[1].toLowerCase() : 'pdf';
};
export const baseName = (name) => String(name || '').replace(NOTE_EXT, '');
/** Whether a note in the library is a converted document (its `fmt`, absent for PDFs). */
export const converted = (f) => !!(f && f.fmt && f.fmt !== 'pdf');

/**
 * What a file really is, from its first bytes: 'pdf', 'hwpx' (a ZIP that starts with Hangul's
 * "mimetype" entry), 'docx' (any other ZIP) or null.
 */
export async function sniff(blob) {
  let head;
  try { head = new Uint8Array(await blob.slice(0, 1024).arrayBuffer()); } catch { return null; }
  const text = String.fromCharCode(...head);
  if (text.includes('%PDF-')) return 'pdf';
  if (head[0] === 0x50 && head[1] === 0x4b && head[2] === 0x03 && head[3] === 0x04) {
    return text.slice(30, 38) === 'mimetype' && text.slice(38, 80).includes('application/hwp+zip') ? 'hwpx' : 'docx';
  }
  return null;
}
/** Types a cloud gives files it doesn't know (a Hangul file is found by its name then). */
const GENERIC_TYPES = ['application/octet-stream', 'application/zip', 'application/x-zip-compressed'];
/** Google Drive types listed in note folders. */
export const DRIVE_TYPES = ['application/pdf', DOCX_TYPE, ...HWPX_TYPES, ...GENERIC_TYPES];
/** A Drive file's format by its type (a generic type: by its name), or null when it isn't a note. */
export function driveFormat(type, name) {
  if (type === 'application/pdf') return 'pdf';
  if (type === DOCX_TYPE) return 'docx';
  if (HWPX_TYPES.includes(type)) return 'hwpx';
  if (GENERIC_TYPES.includes(type) && /\.hwpx$/i.test(name || '')) return 'hwpx';
  return null;
}
/** The tag a converted note shows (format names, not translated). */
export const formatTag = (fmt) => (fmt === 'hwpx' ? 'HWP' : 'Word');
/** Converted formats a file of this kind can be: a ZIP named .docx or .hwpx is what it says. */
export const zipFormat = (kind, name, type) => (kind === 'hwpx' || formatOf(name) === 'hwpx' || HWPX_TYPES.includes(type) ? 'hwpx' : 'docx');

/** Bumped when conversion gets better: copies made by an older version are made again. */
export const CONVERT_VERSION = 1;
