// Checks links.js (Check Links) against a small page in jsdom.
'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { JSDOM } = require('jsdom');

const source = fs.readFileSync(path.resolve(__dirname, '..', '..', 'Resources', 'links.js'), 'utf8');

function page(html) {
  const dom = new JSDOM('<!doctype html><body><article id="content">' + html + '</article></body>',
    { runScripts: 'outside-only' });
  const { window } = dom;
  window.Element.prototype.scrollIntoView = function () { this.scrolled = true; };
  window.eval(source);
  return { window, content: window.document.getElementById('content'), links: window.MDViewLinks };
}

// Values made inside jsdom have its own Array/Object, which strict deep-equal rejects.
const plain = v => JSON.parse(JSON.stringify(v));
const marks = content => Array.from(content.querySelectorAll('a')).map(a => a.dataset.link || null);

test('anchors are settled in the page; file and web links are listed for the app', () => {
  const { content, links } = page(`
    <h2 id="intro">Intro</h2>
    <a href="#intro">ok</a> <a href="#missing">bad</a> <a href="#">top</a>
    <a href="file:///docs/other.md">file</a> <a href="https://example.com/x">web</a>
    <a href="https://example.com/x">same again</a> <a href="mailto:a@b.c">mail</a> <a href="relative.md">unresolved</a>`);
  const r = links.collect(content);
  assert.deepEqual(marks(content), ['ok', 'broken', 'ok', 'pending', 'pending', 'pending', null, null]);
  assert.deepEqual(plain(r.urls), ['file:///docs/other.md', 'https://example.com/x']);
  assert.deepEqual(plain(r.summary), { total: 6, ok: 2, broken: 1, unknown: 0, pending: 3 });
});

test('encoded anchors and name= targets count as found', () => {
  const { content, links } = page('<h2 id="café">x</h2><a name="here"></a><a href="#caf%C3%A9">a</a><a href="#here">b</a>');
  links.collect(content);
  assert.deepEqual(marks(content), [null, 'ok', 'ok']);
});

test('set applies one answer to every link with that href and reports counts', () => {
  const { content, links } = page('<a href="https://a.test/">1</a><a href="https://a.test/">2</a><a href="https://b.test/">3</a>');
  links.collect(content);
  assert.deepEqual(plain(links.set(content, 'https://a.test/', 'broken')),
    { total: 3, ok: 0, broken: 2, unknown: 0, pending: 1 });
  assert.deepEqual(marks(content), ['broken', 'broken', 'pending']);
  assert.equal(links.set(content, 'https://b.test/', 'unknown').pending, 0);
});

test('next walks the broken links, wraps round, and goes backwards', () => {
  const { content, links } = page('<a href="#x">1</a><a href="#y">2</a><a href="#">3</a>');
  links.collect(content); // 1 and 2 are broken
  assert.equal(links.next(content), '1 of 2');
  assert.equal(content.querySelectorAll('.link-focus').length, 1);
  assert.equal(links.next(content), '2 of 2');
  assert.equal(links.next(content), '1 of 2');
  assert.equal(links.next(content, true), '2 of 2');
  assert.equal(content.querySelectorAll('.link-focus').length, 1);
});

test('next says so when nothing is broken', () => {
  const { content, links } = page('<a href="#">top</a>');
  links.collect(content);
  assert.equal(links.next(content), null);
});

test('clear removes every mark', () => {
  const { content, links } = page('<a href="#x">1</a><a href="https://a.test/">2</a>');
  links.collect(content);
  links.next(content);
  links.clear(content);
  assert.deepEqual(marks(content), [null, null]);
  assert.equal(content.querySelectorAll('.link-focus').length, 0);
});
