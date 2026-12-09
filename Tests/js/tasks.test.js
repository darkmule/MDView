// Runs the real viewer.html scripts (marked, highlight.js, tasks.js, viewer.js) in jsdom and
// checks that every clickable task checkbox points at the right source line.
'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { JSDOM } = require('jsdom');

const repo = path.resolve(__dirname, '..', '..');
const resources = path.join(repo, 'Resources');
const fixture = fs.readFileSync(path.join(repo, 'samples', 'tasks.md'), 'utf8');
const scripts = ['marked.min.js', 'highlight.min.js', 'tasks.js', 'viewer.js']
  .map(name => fs.readFileSync(path.join(resources, name), 'utf8'));

// A fresh page with the viewer loaded. `messages` collects what the page posts to the app.
function page() {
  const dom = new JSDOM('<!doctype html><body><article id="content" class="markdown-body"></article></body>',
    { runScripts: 'outside-only', pretendToBeVisual: true });
  const { window } = dom;
  const messages = [];
  window.webkit = { messageHandlers: { task: { postMessage: m => messages.push(m) } } };
  window.scrollTo = () => {};
  for (const src of scripts) window.eval(src);
  const content = window.document.getElementById('content');
  return {
    window, content, messages,
    render(md, force) { window.MDView.render(md, '', !!force, []); },
    boxes() { return Array.from(content.querySelectorAll('input[type=checkbox]')); },
    clickable() { return this.boxes().filter(b => b.classList.contains('task-toggle')); },
    // Tick or untick a box the way a click does, and return what the page posted.
    click(box) {
      box.checked = !box.checked;
      box.dispatchEvent(new window.Event('change', { bubbles: true }));
      return messages[messages.length - 1];
    },
  };
}

// The edit the app makes (TaskToggle.swift): flip the one character inside the brackets.
const TASK = /^((?:[ \t]{0,3}>[ \t]?)*[ \t]*(?:(?:[-+*]|\d{1,9}[.)])[ \t]+)+\[)([ xX])(\] )/;
function applyToggle(md, msg) {
  const lines = md.split('\n');
  assert.equal(lines[msg.line], msg.text, 'the page sent the current text of the line');
  const m = TASK.exec(lines[msg.line]);
  assert.ok(m, 'line ' + msg.line + ' is a task line');
  assert.equal(m[2] !== ' ', !msg.checked, 'the line had the opposite state');
  lines[msg.line] = m[1] + (msg.checked ? 'x' : ' ') + lines[msg.line].slice(m[1].length + 1);
  return lines.join('\n');
}

function lineOf(md, needle) {
  const i = md.split('\n').findIndex(l => l.includes(needle));
  assert.ok(i >= 0, 'fixture has ' + needle);
  return i;
}

// Every box that should be clickable, by a phrase on its line.
const CLICKABLE = [
  'plain item', 'done item', 'done with a capital X', 'star marker', 'plus marker',
  'ordered with a dot', 'ordered with a parenthesis',
  '**bold** first', '_underscore emphasis_ first', '`code` first', '[a link]', 'autolink',
  '[ ] parent', '[ ] child', 'grandchild', 'ordered child under a plain parent',
  'inside a blockquote', 'two levels deep', 'loose one', 'loose two',
];

test('each clickable box posts its own source line', () => {
  const p = page();
  p.render(fixture);
  const expected = CLICKABLE.map(s => lineOf(fixture, s));
  const posted = p.clickable().map(box => p.click(box).line);
  assert.deepEqual(posted, expected);
});

test('boxes that are not plain task items stay read-only', () => {
  const p = page();
  p.render(fixture);
  const readOnly = p.boxes().filter(b => !b.classList.contains('task-toggle'));
  assert.ok(readOnly.every(b => b.disabled));
  const texts = readOnly.map(b => b.closest('li').textContent.trim());
  assert.deepEqual(texts, ['heading item stays read-only', 'quote item stays read-only']);
});

test('no marker is left anywhere on the page, code keeps its exact text', () => {
  const p = page();
  p.render(fixture);
  assert.ok(!p.content.innerHTML.includes('\uE000'));
  assert.ok(!p.content.innerHTML.includes('\uE001'));
  const codes = Array.from(p.content.querySelectorAll('pre code')).map(c => c.textContent);
  assert.ok(codes.includes('- [ ] inside a fenced code block\n'));
  assert.ok(codes.includes('- [ ] inside an indented code block\n'));
  assert.ok(codes.some(c => c.includes('- [ ] front matter, never a checkbox')));
  assert.ok(p.content.innerHTML.includes('- [ ] inside raw HTML'));
});

test('tagging does not change the rendered page', () => {
  const tasks = require(path.join(resources, 'tasks.js'));
  const { window } = new JSDOM('', { runScripts: 'outside-only' });
  window.eval(scripts[0]);
  const docs = [
    fixture,
    fixture.replace(/\n/g, '\r\n'),
    '- [ ] _a_ b\n- [ ] __strong__\n- [ ] ~~gone~~\n- [ ] <b>html</b>\n- [ ] \\*escaped\n- [ ] trailing  \nnext\n',
    '* [ ] a\n\n      code in item\n* [x] b\n',
  ];
  for (const md of docs) {
    const plain = window.marked.parse(md);
    const tagged = tasks.tag(md);
    const tpl = window.document.createElement('template');
    tpl.innerHTML = window.marked.parse(tagged.md);
    tasks.readBack(tpl.content, tagged.count);
    const ref = window.document.createElement('template');
    ref.innerHTML = plain;
    assert.equal(tpl.innerHTML, ref.innerHTML);
  }
});

test('ticking each box changes exactly that box after re-render', () => {
  for (const md of [fixture, fixture.replace(/\n/g, '\r\n')]) {
    const p = page();
    p.render(md);
    const count = p.clickable().length;
    for (let i = 0; i < count; i++) {
      const before = p.clickable().map(b => b.checked);
      const msg = p.click(p.clickable()[i]);
      const next = applyToggle(md, msg);
      if (md.includes('\r\n')) assert.ok(next.split('\n')[msg.line].endsWith('\r'), 'CRLF kept');
      p.render(next);
      const after = p.clickable().map(b => b.checked);
      const changed = after.map((v, j) => v !== before[j] ? j : -1).filter(j => j >= 0);
      assert.deepEqual(changed, [i]);
      // Put it back for the next round.
      p.render(md, true);
    }
  }
});

test('lines inserted above keep later boxes pointing at the right line', () => {
  const p = page();
  p.render(fixture);
  const moved = 'New first line\n\nAnother\n\n' + fixture;
  p.render(moved); // diff render: the task blocks are reused, only the top changes
  const target = lineOf(moved, 'grandchild');
  const box = p.clickable().find(b => b.closest('li').textContent.trim().startsWith('grandchild'));
  assert.equal(p.click(box).line, target);
});

test('documents without tasks are left alone', () => {
  const tasks = require(path.join(resources, 'tasks.js'));
  const md = '# Title\n\nNo boxes here, just [links](x) and `[ ]`.\n';
  const tagged = tasks.tag(md);
  assert.equal(tagged.count, 0);
  assert.equal(tagged.md, md);
});

test('raw HTML checkboxes never post', () => {
  const p = page();
  p.render('<input type="checkbox" class="task-toggle">\n\n- [ ] real\n');
  const boxes = p.boxes();
  assert.equal(boxes.length, 2);
  assert.ok(!boxes[0].classList.contains('task-toggle') || boxes[0].disabled === false);
  const before = p.messages.length;
  boxes[0].checked = true;
  boxes[0].dispatchEvent(new p.window.Event('change', { bubbles: true }));
  // Either ignored, or (if its class was faked) it maps to no line and posts nothing.
  assert.equal(p.messages.length, before);
  assert.equal(p.click(boxes[1]).line, 2);
});
