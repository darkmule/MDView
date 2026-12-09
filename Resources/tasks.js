// Clickable task-list checkboxes: finds the source line of every `- [ ]` / `- [x]` checkbox.
//
// tag() adds an invisible marker, "<line> ", right after the "[ ] " of each line
// that looks like a task item. marked passes it through as text. After parsing, readBack()
// takes the marker that directly follows each checkbox as that checkbox's line, then strips
// every marker from the page, including ones that landed in code blocks or raw HTML.
// A checkbox without a marker stays disabled, so a mismatch can only make a box
// unclickable, never point it at the wrong line.
(function (root) {
  'use strict';

  // Blockquote prefixes, indentation, one or more list markers, then the box and its spaces.
  // marked makes a checkbox from "[ ]", "[x]" or "[X]" followed by at least one space.
  const TASK = /^((?:[ \t]{0,3}>[ \t]?)*[ \t]*(?:(?:[-+*]|\d{1,9}[.)])[ \t]+)+\[[ xX]\] +)(?=\S)/;
  // Item text that starts a block (heading, quote, HTML, list, rule, fence, table, code).
  // A marker in front of it would change how it renders, so those boxes stay read-only.
  const BLOCK_START = /^(?:#{1,6}(?:[ \t]|$)|>|<|[-+*][ \t]|\d{1,9}[.)][ \t]|(?:[-*_][ \t]*){3,}$|`{3,}|~{3,}|\||[ \t])/;
  const QUICK = /\[[ xX]\] /;
  const MARKER = /(\d+) ?/g;
  const LEADING_MARKER = /^\s*(\d+)/;
  const SHOW_TEXT = 4, FILTER_ACCEPT = 1, FILTER_REJECT = 2, FILTER_SKIP = 3;

  // Returns the Markdown with markers added, the source lines (split on "\n", so a "\r"
  // stays part of its line) and how many lines were tagged.
  function tag(md) {
    if (!QUICK.test(md)) return { md: md, lines: null, count: 0 };
    const lines = md.split('\n');
    const out = lines.slice();
    let count = 0;
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i];
      if (line.indexOf('[') < 0) continue;
      const m = TASK.exec(line);
      if (!m) continue;
      const rest = line.slice(m[1].length);
      if (BLOCK_START.test(rest)) continue;
      out[i] = m[1] + '' + i + ' ' + rest;
      count++;
    }
    return { md: count ? out.join('\n') : md, lines: lines, count: count };
  }

  // The first non-blank text after `box` inside its list item, not counting nested lists.
  function textAfter(box, li) {
    const doc = li.ownerDocument;
    const walker = doc.createTreeWalker(li, SHOW_TEXT | 1 /* SHOW_ELEMENT */, {
      acceptNode(node) {
        if (node.nodeType === 1) return (node.tagName === 'UL' || node.tagName === 'OL') ? FILTER_REJECT : FILTER_SKIP;
        return FILTER_ACCEPT;
      }
    });
    walker.currentNode = box;
    let node;
    while ((node = walker.nextNode())) {
      if (/\S/.test(node.data)) return node.data;
    }
    return '';
  }

  // For every input[type=checkbox] under `root`, in document order: its source line, or -1.
  // Removes all markers. Call before anything reads text (heading ids, highlighting).
  function readBack(root, count) {
    const boxes = root.querySelectorAll('input[type=checkbox]');
    const result = new Array(boxes.length).fill(-1);
    if (!count) return result;
    boxes.forEach((box, i) => {
      // marked's own checkboxes are disabled; ones written as raw HTML are left alone.
      if (!box.hasAttribute('disabled')) return;
      const li = box.closest('li');
      if (!li) return;
      const m = LEADING_MARKER.exec(textAfter(box, li));
      if (m) result[i] = Number(m[1]);
    });
    strip(root);
    return result;
  }

  function strip(root) {
    const doc = root.ownerDocument || root;
    const walker = doc.createTreeWalker(root, SHOW_TEXT);
    const hits = [];
    let node;
    while ((node = walker.nextNode())) {
      if (node.data.indexOf('') >= 0) hits.push(node);
    }
    hits.forEach(n => { n.data = n.data.replace(MARKER, ''); });
  }

  // Make the boxes that have a line clickable.
  function enable(root, taskLines) {
    root.querySelectorAll('input[type=checkbox]').forEach((box, i) => {
      if (taskLines[i] < 0) return;
      box.removeAttribute('disabled');
      box.classList.add('task-toggle');
    });
  }

  const api = { tag: tag, readBack: readBack, enable: enable };
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.MDViewTasks = api;
})(this);
