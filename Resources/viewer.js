(function () {
  'use strict';

  const content = document.getElementById('content');
  let hasRendered = false;
  let generation = 0;        // bumps on every render, so a stale chunked render stops
  let keys = [];             // per top-level block: its HTML before highlighting, for reload diffs
  let off = new Set();       // optimisations switched off for benchmark A/B runs
  let taskLines = [];        // per checkbox on the page, in order: its source line, or -1
  let sourceLines = [];      // the rendered Markdown, split on "\n"

  marked.setOptions({ gfm: true, breaks: false });
  hljs.configure({ ignoreUnescapedHTML: true });

  const HAS_SCHEME = /^[a-z][a-z0-9+.-]*:/i;
  const FIRST_CHUNK_CHARS = 12000; // about two screenfuls of text: painted before the rest is added
  const CHUNK_CHARS = 60000;       // later chunks, one per frame

  // Resolve a relative URL against the document's folder.
  function resolve(url, base) {
    if (!url || url.startsWith('#') || HAS_SCHEME.test(url)) return url;
    if (url.startsWith('//')) return 'https:' + url;
    if (!base) return url;
    try { return new URL(url, base).href; } catch (e) { return url; }
  }

  // GitHub-style heading anchors.
  function slugify(text) {
    return text.trim().toLowerCase()
      .replace(/[^\p{L}\p{M}\p{N}\s_-]/gu, '')
      .replace(/\s/g, '-');
  }

  // Show YAML front matter as a code block instead of a horizontal rule + heading.
  function frontMatter(md) {
    const m = /^---[ \t]*\r?\n([\s\S]*?)\r?\n(?:---|\.\.\.)[ \t]*(?:\r?\n|$)/.exec(md);
    if (!m) return md;
    return '````yaml\n' + m[1] + '\n````\n\n' + md.slice(m[0].length);
  }

  const bench = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.bench;
  const timing = {};

  // Markdown -> array of top-level nodes (not yet highlighted, not yet in the page).
  function build(md, base) {
    const t0 = performance.now();
    const tagged = MDViewTasks.tag(md);
    const html = marked.parse(frontMatter(tagged.md));
    const t1 = performance.now();
    const tpl = document.createElement('template');
    tpl.innerHTML = html; // template content is inert: nothing loads yet
    const root = tpl.content;

    // Belt and braces: scripts in HTML parsed this way never run, but drop them (and frames
    // and plugins) so nothing in a document can ever talk to the app's message handlers.
    root.querySelectorAll('script, iframe, frame, object, embed').forEach(el => el.remove());

    // Before anything reads text: find each checkbox's source line and remove the markers.
    taskLines = MDViewTasks.readBack(root, tagged.count);
    sourceLines = tagged.lines || [];
    MDViewTasks.enable(root, taskLines);

    root.querySelectorAll('img[src], video[src], audio[src], source[src]').forEach(el => {
      el.setAttribute('src', resolve(el.getAttribute('src'), base));
    });
    root.querySelectorAll('a[href]').forEach(a => {
      a.setAttribute('href', resolve(a.getAttribute('href'), base));
    });

    const seen = Object.create(null);
    root.querySelectorAll('h1, h2, h3, h4, h5, h6').forEach(h => {
      if (h.id) return;
      const slug = slugify(h.textContent);
      if (!slug) return;
      const n = seen[slug] || 0;
      seen[slug] = n + 1;
      h.id = n ? slug + '-' + n : slug;
    });

    root.querySelectorAll('li input[type=checkbox]').forEach(cb => {
      const li = cb.closest('li');
      if (!li) return;
      li.classList.add('task-list-item');
      if (li.parentElement) li.parentElement.classList.add('contains-task-list');
    });

    // Text nodes between blocks are only whitespace; dropping them keeps blocks and keys aligned.
    const nodes = Array.from(root.children);
    timing.parse = t1 - t0; timing.dom = performance.now() - t1; timing.highlight = 0;
    return nodes;
  }

  function highlight(nodes) {
    const t = performance.now();
    for (const node of nodes) {
      const codes = node.matches('pre') ? node.querySelectorAll(':scope > code') : node.querySelectorAll('pre > code');
      codes.forEach(code => {
        const m = /(?:^|\s)language-([\w+#.-]+)/.exec(code.className);
        if (m && hljs.getLanguage(m[1])) {
          try { hljs.highlightElement(code); } catch (e) { /* leave it plain */ }
        }
      });
    }
    timing.highlight += performance.now() - t;
  }

  // Split nodes into a first chunk (shown at once) and later chunks of about `size` characters.
  function chunks(nodes, first, size) {
    const out = [];
    let cur = [], chars = 0, limit = first;
    for (const node of nodes) {
      cur.push(node);
      chars += node.textContent.length;
      if (chars >= limit) { out.push(cur); cur = []; chars = 0; limit = size; }
    }
    if (cur.length) out.push(cur);
    return out;
  }

  function imagesSettled(root, ms) {
    const pending = Array.from(root.querySelectorAll('img')).filter(img => !img.complete);
    if (!pending.length) return Promise.resolve();
    const loads = pending.map(img => new Promise(done => {
      img.addEventListener('load', done, { once: true });
      img.addEventListener('error', done, { once: true });
    }));
    return Promise.race([Promise.all(loads), new Promise(done => setTimeout(done, ms))]);
  }

  function reportPaint(start, label) {
    if (!bench) return;
    requestAnimationFrame(() => requestAnimationFrame(() => bench.postMessage(
      label + ' js=' + (performance.now() - start).toFixed(1) + 'ms parse=' + timing.parse.toFixed(1) +
      ' dom=' + timing.dom.toFixed(1) + ' hl=' + timing.highlight.toFixed(1))));
  }

  // First render: show the first chunk now, then add the rest one chunk per frame.
  function renderFresh(nodes, start) {
    const gen = generation;
    const parts = off.has('chunk') ? [nodes] : chunks(nodes, FIRST_CHUNK_CHARS, CHUNK_CHARS);
    highlight(parts[0]);
    content.replaceChildren(...parts[0]);
    reportPaint(start, 'first');
    let i = 1;
    const step = () => {
      if (gen !== generation) return; // a newer render took over
      if (i >= parts.length) { reportPaint(start, 'complete'); return; }
      highlight(parts[i]);
      content.append(...parts[i]);
      i += 1;
      requestAnimationFrame(step);
    };
    if (parts.length > 1) requestAnimationFrame(step);
  }

  // Reload: replace only the blocks that changed, so the rest keeps its layout, highlighting and
  // images, and the reader stays where they were.
  function renderDiff(nodes, newKeys, start) {
    const old = Array.from(content.children);
    if (old.length !== keys.length) return false; // a chunked render was still filling in
    let head = 0;
    while (head < old.length && head < nodes.length && keys[head] === newKeys[head]) head++;
    let tail = 0;
    while (tail < old.length - head && tail < nodes.length - head &&
           keys[old.length - 1 - tail] === newKeys[nodes.length - 1 - tail]) tail++;
    const removed = old.slice(head, old.length - tail);
    const added = nodes.slice(head, nodes.length - tail);
    highlight(added);
    const y = window.scrollY;
    const anchor = old[old.length - tail] || null; // first unchanged block after the change
    removed.forEach(n => n.remove());
    added.forEach(n => content.insertBefore(n, anchor));
    window.scrollTo(0, y);
    reportPaint(start, 'diff ' + added.length + '/' + nodes.length);
    return true;
  }

  // Ticking a task checkbox: tell the app which source line to change. The app checks that
  // the line is unchanged, edits it, saves and re-renders; if it refuses, it re-renders from
  // the file, which puts the box back.
  const taskHandler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.task;
  content.addEventListener('change', e => {
    const box = e.target;
    if (!box.classList || !box.classList.contains('task-toggle')) return;
    const i = Array.prototype.indexOf.call(content.querySelectorAll('input[type=checkbox]'), box);
    const line = taskLines[i];
    if (line === undefined || line < 0 || !taskHandler) { box.checked = !box.checked; return; }
    taskHandler.postMessage({ line: line, checked: box.checked, text: sourceLines[line] });
  });

  // In-page #anchor links scroll here instead of navigating.
  document.addEventListener('click', e => {
    const a = e.target.closest && e.target.closest('a[href^="#"]');
    if (!a) return;
    e.preventDefault();
    const id = decodeURIComponent(a.getAttribute('href').slice(1));
    if (!id) { window.scrollTo(0, 0); return; }
    const target = document.getElementById(id) || document.getElementsByName(id)[0];
    if (target) target.scrollIntoView();
  });

  window.MDView = {
    // force: rebuild everything (Cmd-R), even blocks that look unchanged.
    render(md, base, force, offList) {
      const start = performance.now();
      off = new Set(offList || []);
      generation += 1;
      const nodes = build(md, base);
      const newKeys = nodes.map(n => n.outerHTML);

      if (!hasRendered) {
        hasRendered = true;
        renderFresh(nodes, start);
        window.scrollTo(0, 0);
      } else if (force || off.has('diff') || !renderDiff(nodes, newKeys, start)) {
        // Full rebuild: keep the reader where they were while images re-layout.
        const y = window.scrollY;
        content.style.minHeight = content.offsetHeight + 'px';
        highlight(nodes);
        content.replaceChildren(...nodes);
        window.scrollTo(0, y);
        imagesSettled(content, 1500).then(() => { content.style.minHeight = ''; });
        reportPaint(start, 'full');
      }
      keys = newKeys;
    },

    // Link check (see links.js). The app calls these; each returns counts for the toolbar.
    checkLinks() { return MDViewLinks.collect(content); },
    setLinkStatus(href, status) { return MDViewLinks.set(content, href, status); },
    clearLinks() { MDViewLinks.clear(content); },
    nextBrokenLink(backwards) { return MDViewLinks.next(content, backwards); },

    selectionText() {
      return String(window.getSelection() || '');
    }
  };
})();
