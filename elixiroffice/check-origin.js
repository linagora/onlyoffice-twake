// Check that an editor API script of ElixirOffice (api.js) handles the
// elixirBrowserKeys messages of the editor's own frame only: the origin check.
//
// ElixirOffice's api.js adds a message listener to the page that loads it, such
// as Drive's: through it, the editor's frame asks the page for the browser's
// status, for full screen and for the install prompt. This check runs the script
// in a fake page, opens an editor with DocsAPI.DocEditor as Drive does, then
// sends each of these requests:
//   - from the editor's frame, at the editor's origin: each must be handled;
//   - from another site's frame: each must be ignored;
//   - from the editor's frame at another origin, and from another frame at the
//     editor's origin: the status request must be ignored.
// In a browser, the message event gives the origin and the window of the sender;
// the fake page gives them in the same way.
//
// Usage: node check-origin.js < api.js, or check-origin.sh < api.js, which runs it
// with Node's image.
'use strict';
const fs = require('node:fs');
const vm = require('node:vm');

const DRIVE = 'https://drive.example'; // the page that loads the script
const OFFICE = 'https://office.example'; // the Document Server, the editor's origin
const OTHER = 'https://other.example'; // another site

const script = fs.readFileSync(0, 'utf8');

// A frame's window: it records what the page posts to it.
function frameWindow() {
  return {
    received: [],
    postMessage(message) {
      this.received.push(message);
    },
  };
}

// The page: the window the script runs in, with its document.
const listeners = { window: {}, document: {} };
function listen(target) {
  return (type, fn) => {
    (listeners[target][type] = listeners[target][type] || []).push(fn);
  };
}
function unlisten(target) {
  return (type, fn) => {
    listeners[target][type] = (listeners[target][type] || []).filter((f) => f !== fn);
  };
}
function dispatch(target, type, event) {
  for (const fn of [...(listeners[target][type] || [])]) fn(event);
}

const iframes = [];
const counts = { fullscreen: 0, prompt: 0 };
const alerts = [];
function element(tag) {
  const attributes = {};
  return {
    tagName: tag.toUpperCase(),
    style: {},
    contentWindow: null,
    setAttribute(name, value) {
      attributes[name] = String(value);
    },
    getAttribute(name) {
      return name in attributes ? attributes[name] : null;
    },
  };
}
// A frame of the page that the script did not open.
function pageFrame() {
  const frame = element('iframe');
  frame.contentWindow = frameWindow();
  iframes.push(frame);
  return frame;
}
const placeholder = {
  id: 'placeholder',
  parentNode: {
    // The editor's frame takes the place of the placeholder: it gets its window.
    replaceChild(frame) {
      frame.contentWindow = frameWindow();
      iframes.push(frame);
    },
  },
};
const document = {
  currentScript: null,
  fullscreenElement: null,
  body: { style: {} },
  documentElement: {
    requestFullscreen() {
      counts.fullscreen += 1;
      return Promise.resolve();
    },
  },
  addEventListener: listen('document'),
  removeEventListener: unlisten('document'),
  createElement: element,
  getElementById: (id) => (id === placeholder.id ? placeholder : null),
  getElementsByName: (name) => iframes.filter((f) => f.name === name),
  getElementsByTagName(tag) {
    if (tag.toLowerCase() === 'script') return [{ src: `${OFFICE}/web-apps/apps/api/documents/api.js` }];
    if (tag.toLowerCase() === 'iframe') return iframes.slice();
    return [];
  },
};
const storage = new Map();
const window = vm.createContext({
  document,
  console,
  setTimeout,
  clearTimeout,
  navigator: { userAgent: 'Mozilla/5.0 (X11; Linux x86_64) Chrome/140.0 Safari/537.36', platform: 'Linux x86_64' },
  location: { origin: DRIVE, href: `${DRIVE}/`, protocol: 'https:', host: 'drive.example', hostname: 'drive.example', search: '', hash: '' },
  localStorage: {
    getItem: (key) => (storage.has(key) ? storage.get(key) : null),
    setItem: (key, value) => storage.set(key, String(value)),
    removeItem: (key) => storage.delete(key),
  },
  matchMedia: () => ({ matches: false }),
  alert: (message) => alerts.push(message),
  addEventListener: listen('window'),
  removeEventListener: unlisten('window'),
});
window.window = window;
window.self = window;
window.top = window;
window.parent = window;

vm.runInContext(script, window, { filename: 'api.js' });

new window.DocsAPI.DocEditor(placeholder.id, {
  documentType: 'word',
  document: { fileType: 'docx', key: 'check-origin', title: 'check.docx', url: `${DRIVE}/files/check.docx` },
  editorConfig: {},
});
const editor = iframes.find((f) => f.name === 'frameEditor');
if (!editor || alerts.length !== 0) {
  console.log(`FAIL no editor frame: DocsAPI.DocEditor opened ${iframes.length} frames${alerts.length ? `, alerts: ${alerts.join(' | ')}` : ''}`);
  console.log('origin check failed');
  process.exit(1);
}
if (!editor.src.startsWith(`${OFFICE}/`)) {
  console.log(`FAIL the editor's frame is not on the Document Server: ${editor.src}`);
  console.log('origin check failed');
  process.exit(1);
}
// The senders of the requests: a frame's window, and the origin of the page in it.
const editorFrame = { source: editor.contentWindow, origin: OFFICE };
const otherSiteFrame = { source: pageFrame().contentWindow, origin: OTHER };
const editorFrameAtOtherOrigin = { source: editor.contentWindow, origin: OTHER };
const otherFrameAtEditorOrigin = { source: pageFrame().contentWindow, origin: OFFICE };

// Sends a request to the page, as a frame of the page would, and tells whether
// the page handled it: answered the status request, went full screen, or showed
// the install prompt that the browser offered just before.
function sendRequest(sender, request) {
  const before = { received: sender.source.received.length, ...counts };
  if (request.do === 'install') {
    dispatch('window', 'beforeinstallprompt', {
      preventDefault() {},
      prompt() {
        counts.prompt += 1;
      },
    });
  }
  dispatch('window', 'message', { data: { elixirBrowserKeys: request }, ...sender });
  if (request.ask === 'status') {
    return sender.source.received.slice(before.received).some((m) => m && m.elixirBrowserKeysStatus);
  }
  if (request.do === 'fullscreen') return counts.fullscreen > before.fullscreen;
  return counts.prompt > before.prompt;
}

const STATUS = { ask: 'status' };
const FULLSCREEN = { do: 'fullscreen' };
const INSTALL = { do: 'install' };
let failed = 0;
function expect(expected, what, sender, request) {
  const got = sendRequest(sender, request) ? 'handled' : 'ignored';
  if (got === expected) {
    console.log(`ok   ${what}: ${got}`);
  } else {
    console.log(`FAIL ${what}: ${got}, should be ${expected}`);
    failed += 1;
  }
}

expect('handled', "the editor's frame asks for the status", editorFrame, STATUS);
expect('handled', "the editor's frame asks for full screen", editorFrame, FULLSCREEN);
expect('handled', "the editor's frame asks for the install prompt", editorFrame, INSTALL);
expect('ignored', "another site's frame asks for the status", otherSiteFrame, STATUS);
expect('ignored', "another site's frame asks for full screen", otherSiteFrame, FULLSCREEN);
expect('ignored', "another site's frame asks for the install prompt", otherSiteFrame, INSTALL);
expect('ignored', "the editor's frame, at another origin, asks for the status", editorFrameAtOtherOrigin, STATUS);
expect('ignored', "another frame, at the editor's origin, asks for the status", otherFrameAtEditorOrigin, STATUS);

if (failed !== 0) {
  console.log(`origin check failed: ${failed} requests`);
  process.exit(1);
}
console.log('origin check passed');
