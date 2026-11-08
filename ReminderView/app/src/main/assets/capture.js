// Collects the names of the user's Reminders lists (and, when possible, how many open reminders
// each has) for the home-screen widget, and hands them to the app through ReminderViewBridge.
// Primary source: the CloudKit responses iCloud.com loads. Fallback: the list names on screen.
(function () {
  if (window.__reminderViewCapture) return;
  window.__reminderViewCapture = true;

  var lists = {};      // list recordName -> { name, deleted }
  var reminders = {};  // reminder recordName -> { list, open }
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
      reminders[record.recordName] = {
        list: ref && ref.recordName,
        open: !gone && value(fields.Completed) !== 1
      };
    }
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
    var out = [];
    listOrder.forEach(function (id) {
      var l = lists[id];
      if (l && !l.deleted && l.name) out.push({ name: l.name, count: anyReminder ? (counted[id] || 0) : null });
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
})();
