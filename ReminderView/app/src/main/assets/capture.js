// Collects the user's Reminders lists (and, when possible, their open reminders) for the
// home-screen widget, and hands them to the app through ReminderViewBridge.
// Primary source: the CloudKit responses iCloud.com loads. Fallback: the list names on screen.
(function () {
  if (window.__reminderViewCapture) return;
  window.__reminderViewCapture = true;

  var lists = {};      // list recordName -> { name, deleted }
  var reminders = {};  // reminder recordName -> { list, open, title, due, doc }
  var listOrder = [];
  var lastSent = '';
  var haveCloudKit = false;

  function value(field) { return field && field.value; }

  function absorbRecord(record) {
    if (!record || typeof record.recordName !== 'string') return;
    var fields = record.fields || {};
    var gone = record.deleted === true || value(fields.Deleted) === 1;
    if (record.recordType === 'List') {
      var name = value(fields.Name) || value(fields.Title);
      if (typeof name !== 'string' && !lists[record.recordName]) return;
      if (!lists[record.recordName]) listOrder.push(record.recordName);
      lists[record.recordName] = {
        name: typeof name === 'string' ? name : lists[record.recordName].name,
        deleted: gone
      };
    } else if (record.recordType === 'Reminder') {
      var ref = value(fields.List);
      var due = value(fields.DueDate);
      var entry = reminders[record.recordName] || (reminders[record.recordName] = {});
      entry.list = ref && ref.recordName;
      entry.open = !gone && value(fields.Completed) !== 1;
      entry.due = typeof due === 'number' ? due : null;
      var plainTitle = value(fields.Title);
      if (typeof plainTitle === 'string' && plainTitle.trim()) entry.title = plainTitle.trim();
      var doc = value(fields.TitleDocument);
      if (typeof doc === 'string' && doc !== entry.doc) {
        entry.doc = doc;
        decodeTitle(doc).then(function (title) {
          if (title && entry.doc === doc) {
            entry.title = title;
            scheduleCloudKitSend();
          }
        }, function () {});
      }
    }
  }

  // --- Reminder titles -------------------------------------------------------------------
  // A reminder's title arrives as TitleDocument: base64 of a (usually gzip-compressed) protobuf
  // "versioned document" whose text sits in a nested string field. Decode the protobuf
  // generically and take the longest piece of readable text in it.

  function base64Bytes(text) {
    var raw = atob(text);
    var bytes = new Uint8Array(raw.length);
    for (var i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
    return bytes;
  }

  function inflate(bytes) {
    var format = bytes[0] === 0x1f && bytes[1] === 0x8b ? 'gzip'
      : (bytes[0] === 0x78 ? 'deflate' : null);
    if (!format || typeof DecompressionStream === 'undefined') return Promise.resolve(bytes);
    var stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream(format));
    return new Response(stream).arrayBuffer().then(function (buffer) { return new Uint8Array(buffer); });
  }

  var utf8 = new TextDecoder('utf-8', { fatal: true });

  function readableText(bytes) {
    try {
      var text = utf8.decode(bytes);
      return /^[^\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffd]+$/.test(text) && /\S/.test(text) ? text : null;
    } catch (e) {
      return null;
    }
  }

  // Collects readable strings from every length-delimited field, recursing into the ones that
  // themselves parse as protobuf messages. Returns false when bytes are not a valid message.
  function protobufStrings(bytes, depth, out) {
    if (depth > 8) return false;
    var pos = 0;
    function varint() {
      var result = 0, shift = 0, b;
      do {
        if (pos >= bytes.length || shift > 49) throw new Error('varint');
        b = bytes[pos++];
        result += (b & 0x7f) * Math.pow(2, shift);
        shift += 7;
      } while (b & 0x80);
      return result;
    }
    var found = [];
    try {
      while (pos < bytes.length) {
        var key = varint();
        var wire = key % 8;
        if (key < 8) return false;
        if (wire === 0) varint();
        else if (wire === 1) pos += 8;
        else if (wire === 5) pos += 4;
        else if (wire === 2) {
          var length = varint();
          if (pos + length > bytes.length) return false;
          var chunk = bytes.subarray(pos, pos + length);
          pos += length;
          var text = readableText(chunk);
          if (text) found.push(text);
          protobufStrings(chunk, depth + 1, found);
        } else return false;
        if (pos > bytes.length) return false;
      }
    } catch (e) {
      return false;
    }
    Array.prototype.push.apply(out, found);
    return true;
  }

  function decodeTitle(doc) {
    return inflate(base64Bytes(doc)).then(function (bytes) {
      var strings = [];
      protobufStrings(bytes, 0, strings);
      var best = null;
      strings.forEach(function (s) {
        var t = s.trim();
        if (t && (!best || t.length > best.length)) best = t;
      });
      return best && best.length <= 300 ? best : (best ? best.slice(0, 300) : null);
    });
  }

  var sendTimer = null;
  function scheduleCloudKitSend() {
    if (sendTimer) return;
    sendTimer = setTimeout(function () {
      sendTimer = null;
      send('cloudkit', cloudKitSnapshot());
    }, 300);
  }

  function walk(node, depth) {
    if (!node || typeof node !== 'object' || depth > 6) return;
    if (Array.isArray(node)) {
      for (var i = 0; i < node.length; i++) walk(node[i], depth + 1);
      return;
    }
    if (typeof node.recordType === 'string') { absorbRecord(node); return; }
    for (var key in node) walk(node[key], depth + 1);
  }

  function cloudKitSnapshot() {
    var counted = {};
    var anyReminder = false;
    for (var id in reminders) {
      anyReminder = true;
      var r = reminders[id];
      if (r.open && r.list) counted[r.list] = (counted[r.list] || 0) + 1;
    }
    var items = {};
    for (var rid in reminders) {
      var rem = reminders[rid];
      if (rem.open && rem.list && rem.title) (items[rem.list] = items[rem.list] || []).push(rem);
    }
    var out = [];
    listOrder.forEach(function (id) {
      var l = lists[id];
      if (!l || l.deleted || !l.name) return;
      // Reminders with a due date first, soonest first; the rest keep their order.
      var listItems = (items[id] || []).slice().sort(function (a, b) {
        if (a.due === b.due) return 0;
        if (a.due === null) return 1;
        if (b.due === null) return -1;
        return a.due - b.due;
      }).slice(0, 50).map(function (r) { return { title: r.title, due: r.due }; });
      out.push({ name: l.name, count: anyReminder ? (counted[id] || 0) : null, items: listItems });
    });
    return out;
  }

  function send(source, items) {
    if (!items.length || !window.ReminderViewBridge) return;
    var message = JSON.stringify({ source: source, lists: items });
    if (message === lastSent) return;
    lastSent = message;
    window.ReminderViewBridge.postMessage(message);
  }

  function absorbResponse(json) {
    var before = listOrder.length;
    walk(json, 0);
    if (listOrder.length || before) {
      haveCloudKit = true;
      send('cloudkit', cloudKitSnapshot());
    }
  }

  function isCloudKit(url) { return String(url).indexOf('ckdatabasews') >= 0; }

  var originalFetch = window.fetch;
  if (originalFetch) {
    window.fetch = function (input) {
      var promise = originalFetch.apply(this, arguments);
      try {
        var url = input && input.url ? input.url : input;
        if (isCloudKit(url)) {
          promise.then(function (response) {
            response.clone().json().then(absorbResponse, function () {});
          }, function () {});
        }
      } catch (e) {}
      return promise;
    };
  }

  var open = XMLHttpRequest.prototype.open;
  var sendRequest = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (method, url) {
    this.__reminderViewUrl = url;
    return open.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function () {
    if (this.__reminderViewUrl && isCloudKit(this.__reminderViewUrl)) {
      this.addEventListener('load', function () {
        try {
          var type = this.responseType;
          if (type === '' || type === 'text') absorbResponse(JSON.parse(this.responseText));
          else if (type === 'json') absorbResponse(this.response);
        } catch (e) {}
      });
    }
    return sendRequest.apply(this, arguments);
  };

  // Fallback when list names are not readable from CloudKit (e.g. Advanced Data Protection):
  // read the sidebar the Reminders page shows.
  function screenSnapshot() {
    var roots = document.querySelectorAll('nav, aside, [role="navigation"], [role="tree"], [role="listbox"]');
    var out = [];
    var seen = {};
    Array.prototype.forEach.call(roots, function (root) {
      var items = root.querySelectorAll('[role="treeitem"], [role="option"], [role="listitem"], li');
      Array.prototype.forEach.call(items, function (el) {
        var lines = (el.innerText || '').split('\n').map(function (s) { return s.trim(); })
          .filter(function (s) { return s; });
        if (!lines.length) return;
        var last = lines[lines.length - 1];
        var count = lines.length > 1 && /^\d+$/.test(last) ? parseInt(last, 10) : null;
        var name = lines[0];
        if (name.length > 80 || seen[name]) return;
        seen[name] = true;
        out.push({ name: name, count: count });
      });
    });
    return out;
  }

  setInterval(function () {
    if (haveCloudKit || location.pathname.indexOf('/reminders') !== 0 || !document.body) return;
    send('screen', screenSnapshot());
  }, 4000);

  // --- Completing a reminder from the widget -------------------------------------------
  // Done through the page itself, as if the user ticked the checkbox, so iCloud.com saves the
  // change the way it always does, sync metadata included. Gives up rather than guess when the
  // match is ambiguous, so it never ticks the wrong reminder.

  var SIDEBAR = 'nav, aside, [role="navigation"], [role="tree"], [role="listbox"]';
  var CHECKBOX = '[role="checkbox"], input[type="checkbox"], [aria-label*="complete" i], [aria-label*="완료"]';

  function norm(text) { return String(text || '').replace(/\s+/g, ' ').trim(); }

  function visible(el) {
    var rect = el.getBoundingClientRect();
    return rect.width > 0 && rect.height > 0;
  }

  function isField(el) { return el.tagName === 'INPUT' || el.tagName === 'TEXTAREA'; }

  function findListLink(name) {
    var target = norm(name);
    var found = null;
    Array.prototype.some.call(document.querySelectorAll(SIDEBAR), function (root) {
      return Array.prototype.some.call(root.querySelectorAll('*'), function (el) {
        if (el.children.length || !visible(el) || norm(el.textContent) !== target) return false;
        found = el.closest('[role="treeitem"], [role="option"], [role="listitem"], li, a, button') || el;
        return true;
      });
    });
    return found;
  }

  function findTitles(title) {
    var target = norm(title);
    var out = [];
    Array.prototype.forEach.call(document.querySelectorAll('input, textarea, [contenteditable], span, div, p, label'), function (el) {
      if (el.closest(SIDEBAR) || !visible(el)) return;
      if (!isField(el) && el.children.length) return;
      if (norm(isField(el) ? el.value : el.textContent) === target) out.push(el);
    });
    return out;
  }

  // The checkbox of a reminder row: the only checkbox in the nearest ancestor that has one.
  function findCheckbox(el) {
    for (var node = el.parentElement, depth = 0; node && depth < 8; node = node.parentElement, depth++) {
      var boxes = node.querySelectorAll(CHECKBOX);
      if (boxes.length === 1) return boxes[0];
      if (boxes.length > 1) return null;
    }
    return null;
  }

  function isChecked(box) { return box.getAttribute('aria-checked') === 'true' || box.checked === true; }

  window.__reminderViewComplete = function (listName, title) {
    var started = Date.now();
    var listSelected = false;

    function report(ok, reason) {
      if (window.ReminderViewBridge) {
        window.ReminderViewBridge.postMessage(JSON.stringify({
          type: 'complete', ok: ok, reason: reason, list: listName, title: title
        }));
      }
    }

    function step() {
      if (Date.now() - started > 25000) return report(false, 'timeout');
      if (!document.body) return setTimeout(step, 800);

      // Open the right list first, so a reminder with the same title elsewhere is never touched.
      if (!listSelected) {
        var link = findListLink(listName);
        if (link) {
          link.click();
          listSelected = true;
          return setTimeout(step, 1200);
        }
        if (Date.now() - started < 10000) return setTimeout(step, 800);
        return report(false, 'list-not-found');
      }

      var matches = findTitles(title);
      if (!matches.length) return setTimeout(step, 800);
      if (matches.length > 1) return report(false, 'duplicate');
      var box = findCheckbox(matches[0]);
      if (!box) return report(false, 'no-checkbox');
      if (isChecked(box)) return report(true, 'already');
      box.click();
      setTimeout(function () {
        var done = isChecked(box) || !document.contains(box);
        report(done, done ? 'clicked' : 'not-changed');
      }, 1500);
    }

    step();
  };
})();
