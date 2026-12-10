// Link check: marks every link in the page as ok, broken or unknown.
//
// The page can settle #anchor links by itself. File and web links are listed for the app to
// check (collect), and the app reports each answer back (set). Marks live in a data-link
// attribute on the <a>: "pending", "ok", "broken" or "unknown". viewer.css draws them.
(function (root) {
  'use strict';

  const CHECKED = new Set(['http:', 'https:', 'file:']);
  let cursor = null; // the broken link Next Broken Link last jumped to

  function decode(s) {
    try { return decodeURIComponent(s); } catch (e) { return s; }
  }

  function summary(content) {
    const s = { total: 0, ok: 0, broken: 0, unknown: 0, pending: 0 };
    content.querySelectorAll('a[data-link]').forEach(a => {
      s.total += 1;
      s[a.dataset.link] += 1;
    });
    return s;
  }

  // Marks anchors now, and returns the distinct file and web URLs the app should check.
  function collect(content) {
    const urls = new Set();
    content.querySelectorAll('a[href]').forEach(a => {
      const href = a.getAttribute('href');
      if (href.startsWith('#')) {
        const id = decode(href.slice(1));
        const ok = !id || content.ownerDocument.getElementById(id) ||
          content.ownerDocument.getElementsByName(id)[0];
        a.dataset.link = ok ? 'ok' : 'broken';
        return;
      }
      let url;
      try { url = new URL(href); } catch (e) { delete a.dataset.link; return; } // not resolvable
      if (!CHECKED.has(url.protocol)) { delete a.dataset.link; return; } // mailto:, tel:, ...
      a.dataset.link = 'pending';
      urls.add(href);
    });
    return { urls: Array.from(urls), summary: summary(content) };
  }

  // The app's answer for one URL: applies to every link with that href.
  function set(content, href, status) {
    content.querySelectorAll('a[data-link]').forEach(a => {
      if (a.getAttribute('href') === href) a.dataset.link = status;
    });
    return summary(content);
  }

  function clear(content) {
    cursor = null;
    content.querySelectorAll('a[data-link]').forEach(a => {
      delete a.dataset.link;
      a.classList.remove('link-focus');
    });
  }

  // Scroll to the next broken link after the last one shown, wrapping round at the end.
  // Returns "n of m", or null if nothing is broken.
  function next(content, backwards) {
    const broken = Array.from(content.querySelectorAll('a[data-link="broken"]'));
    if (!broken.length) return null;
    let i = cursor ? broken.indexOf(cursor) : -1;
    i = backwards ? (i <= 0 ? broken.length - 1 : i - 1) : (i + 1) % broken.length;
    if (cursor) cursor.classList.remove('link-focus');
    cursor = broken[i];
    cursor.scrollIntoView({ block: 'center' });
    cursor.classList.add('link-focus');
    return (i + 1) + ' of ' + broken.length;
  }

  const api = { collect: collect, set: set, clear: clear, next: next, summary: summary };
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.MDViewLinks = api;
})(this);
