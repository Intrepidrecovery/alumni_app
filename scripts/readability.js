#!/usr/bin/env node
/**
 * Reading level check for the Intrepid Connect alumni app.
 *
 *   node scripts/readability.js            summary, plus every sentence above the target
 *   node scripts/readability.js --all      every string with its grade
 *   node scripts/readability.js --json     machine-readable output
 *   node scripts/readability.js --check    exit 1 if a target is missed
 *
 * No network, no dependencies beyond Node. It extracts the alumni-facing strings from:
 *   - LWC templates (text and static aria-label / title / placeholder values) and LWC
 *     JavaScript string literals that read like copy (tests are skipped),
 *   - the Alumni_Daily_Reading__mdt records (title and body),
 *   - the alumni-facing Apex strings (the invite email and text message; the rest of the Apex
 *     returns codes such as SESSION_INVALID, and the staff-only Flow messages are left out),
 *   - the sandbox resource seed script (resource titles and descriptions).
 *
 * Grading: Flesch-Kincaid grade = 0.39 * (words / sentences) + 11.8 * (syllables / words) - 15.59.
 * Only strings that are a sentence or more are graded (3+ words with . ! or ?, or 6+ words);
 * short labels such as "Sign out" are listed but not graded. "Overall" pools every graded
 * string's words, sentences and syllables; "mean" is the average of the per-string grades.
 *
 * Syllable heuristic (good enough to compare before and after, not exact):
 *   - a word is split on hyphens and each part counted ("check-in" = 2);
 *   - letters only, lower case; words of 3 letters or fewer are 1 syllable;
 *   - a silent ending "e", "es" or "ed" (not after l or a vowel) is dropped, a leading "y" is
 *     dropped, then each run of 1-2 vowels (a e i o u y) is one syllable, minimum 1;
 *   - an all-caps abbreviation of 2-4 letters is spelled out (AM = 2, SMS = 3);
 *   - a number counts its non-zero digits (988 = 3, 8:00 = 1), minimum 1.
 * Sentences end at . ! ? or an ellipsis followed by a space or the end of the string; a string
 * with no end mark is one sentence. Dashes between words (– —) split words.
 */
"use strict";

const fs = require("fs");
const path = require("path");

const ROOT = path.resolve(__dirname, "..");
const LWC = path.join(ROOT, "force-app/main/default/lwc");
const CMDT = path.join(ROOT, "force-app/main/default/customMetadata");
const CLASSES = path.join(ROOT, "force-app/main/default/classes");
const SEED = path.join(ROOT, "scripts/apex/seedAlumniResources.apex");

const TARGET_STRING = 7.0;
const TARGET_OVERALL = 6.5;
const TARGET_SENTENCE_WORDS = 14;

function decode(text) {
  return text
    .replace(/&nbsp;/g, " ")
    .replace(/&amp;/g, "&")
    .replace(/&apos;|&#39;/g, "'")
    .replace(/&quot;/g, '"')
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&hellip;/g, "…");
}

function clean(text) {
  return decode(text).replace(/\s+/g, " ").trim();
}

// ---------------------------------------------------------------------------------------------
// Grading
// ---------------------------------------------------------------------------------------------

function wordSyllables(part) {
  if (/^[A-Z]{2,4}$/.test(part)) {
    return part.length;
  }
  if (/\d/.test(part) && !/[a-z]/i.test(part)) {
    return Math.max(1, (part.match(/[1-9]/g) || []).length);
  }
  let w = part.toLowerCase().replace(/[^a-z]/g, "");
  if (!w) {
    return 0;
  }
  if (w.length <= 3) {
    return 1;
  }
  w = w.replace(/(?:[^laeiouy]es|[^laeiouy]ed|[^laeiouy]e)$/, "");
  w = w.replace(/^y/, "");
  const groups = w.match(/[aeiouy]{1,2}/g);
  return Math.max(1, groups ? groups.length : 0);
}

/** Syllables in one word ("check-in" counts both parts). */
function syllables(word) {
  return String(word)
    .split("-")
    .filter((p) => /[a-z0-9]/i.test(p))
    .reduce((n, p) => n + wordSyllables(p), 0);
}

function words(text) {
  return String(text)
    .replace(/[–—]/g, " ")
    .split(/\s+/)
    .map((w) => w.replace(/^[^a-z0-9]+|[^a-z0-9]+$/gi, ""))
    .filter((w) => /[a-z0-9]/i.test(w));
}

function sentenceCount(text) {
  const parts = String(text)
    .split(/(?:[.!?]+|…)(?=\s|$)/)
    .filter((s) => words(s).length > 0);
  return Math.max(1, parts.length);
}

/** Flesch-Kincaid numbers for one string. */
function grade(text) {
  const w = words(text);
  const s = sentenceCount(text);
  const syl = w.reduce((n, x) => n + Math.max(1, syllables(x)), 0);
  const fk =
    w.length === 0
      ? 0
      : 0.39 * (w.length / s) + 11.8 * (syl / w.length) - 15.59;
  return {
    words: w.length,
    sentences: s,
    syllables: syl,
    grade: Math.round(fk * 10) / 10
  };
}

/** A sentence or more: 3+ words with an end mark, or 6+ words. */
function isSentence(text) {
  const n = words(text).length;
  return n >= 6 || (n >= 3 && /[.!?]/.test(text));
}

// ---------------------------------------------------------------------------------------------
// Extraction
// ---------------------------------------------------------------------------------------------

const INLINE = /^(a|span|strong|b|em|template|abbr)$/i;

function fromTemplate(file) {
  const out = [];
  let html = fs.readFileSync(file, "utf8").replace(/<!--[\s\S]*?-->/g, "");
  // Static attribute copy.
  for (const m of html.matchAll(
    /\s(aria-label|title|placeholder|alt)="([^"{}]*)"/g
  )) {
    if (/[a-z]{2}/i.test(m[2])) {
      out.push(clean(m[2]));
    }
  }
  // Text: inline tags join, other tags split. A list row's title and description are
  // inline spans styled as separate lines, so they are read as separate strings.
  html = html.replace(
    /<(\/?)([a-z][\w-]*)([^>]*)>/gi,
    (all, close, tag, attrs) =>
      INLINE.test(tag) && !/class="[^"]*ir-row__(title|desc)/.test(attrs)
        ? ""
        : "\u0001"
  );
  html
    .split("\u0001")
    .map((t) => clean(t.replace(/\{[^}]*\}/g, " ")))
    .filter((t) => /[a-z]{2}/i.test(t) && words(t).length > 0)
    .forEach((t) => out.push(t));
  return out;
}

function looksLikeCopy(s) {
  if (!/\s/.test(s) || !/[a-z]{2}/i.test(s)) {
    return false;
  }
  if (/[{}=<>\\]|@salesforce|^c\/|\bvar\(|^\w+[-_]\w+(\s|$)/.test(s)) {
    return false;
  }
  if ((s.match(/\d/g) || []).length > s.length / 4) {
    return false; // svg paths and other number strings
  }
  if (/^[a-z]/.test(s) && !/^(of|to|in|and|or)\s/.test(s)) {
    return false; // class names, ids and other code strings start lower case
  }
  return true;
}

function fromScript(file) {
  const src = fs
    .readFileSync(file, "utf8")
    .replace(/\/\*[\s\S]*?\*\//g, "")
    .replace(/^\s*\/\/.*$/gm, "");
  const out = [];
  const re = /"((?:[^"\\\n]|\\.)*)"|`((?:[^`\\]|\\.)*)`/g;
  for (const m of src.matchAll(re)) {
    const raw = m[1] !== undefined ? m[1] : m[2];
    // Interpolated values become "3"; such a string is graded only when it has 6+ words.
    const partial = /\$\{/.test(raw);
    const s = clean(
      raw
        .replace(/\$\{[^}]*\}/g, "3")
        .replace(/\\n/g, " ")
        .replace(/\\(.)/g, "$1")
    );
    if (looksLikeCopy(s)) {
      out.push(partial ? { text: s, partial } : s);
    }
  }
  return out;
}

function listLwc() {
  const items = [];
  for (const dir of fs.readdirSync(LWC).sort()) {
    const base = path.join(LWC, dir);
    if (!fs.statSync(base).isDirectory()) {
      continue;
    }
    for (const f of fs.readdirSync(base).sort()) {
      const file = path.join(base, f);
      const rel = path.relative(ROOT, file);
      if (f.endsWith(".html")) {
        fromTemplate(file).forEach((text) => items.push({ source: rel, text }));
      } else if (f.endsWith(".js") && !f.endsWith(".test.js")) {
        fromScript(file).forEach((t) =>
          items.push(
            typeof t === "string"
              ? { source: rel, text: t }
              : { source: rel, ...t }
          )
        );
      }
    }
  }
  return items;
}

function listReadings() {
  const items = [];
  for (const f of fs.readdirSync(CMDT).sort()) {
    if (!f.startsWith("Alumni_Daily_Reading.")) {
      continue;
    }
    const xml = fs.readFileSync(path.join(CMDT, f), "utf8");
    const rel = path.relative(ROOT, path.join(CMDT, f));
    for (const field of ["Title__c", "Body__c"]) {
      const m = new RegExp(
        `<field>${field}</field>\\s*<value[^>]*>([\\s\\S]*?)</value>`
      ).exec(xml);
      if (m) {
        items.push({ source: `${rel} ${field}`, text: clean(m[1]) });
      }
    }
  }
  return items;
}

function listApex() {
  const items = [];
  const add = (file, re) => {
    const p = path.join(CLASSES, file);
    if (!fs.existsSync(p)) {
      return;
    }
    const src = fs.readFileSync(p, "utf8");
    for (const m of src.matchAll(re)) {
      items.push({ source: path.relative(ROOT, p), text: clean(m[1]) });
    }
  };
  // Alumni-facing: invite email and text, business hours, resource group and milestone labels.
  add("AlumniEmailSender.cls", /'(Your Intrepid Connect link[^']*)'/g);
  add("AlumniCtmSmsSender.cls", /'(Your Intrepid Connect link[^']*)'/g);
  add("AlumniAppController.cls", /BUSINESS_HOURS = '([^']*)'/g);
  add("AlumniAppController.cls", /return '(\d+ (?:months?|years?))'/g);
  return items;
}

function listSeed() {
  if (!fs.existsSync(SEED)) {
    return [];
  }
  const src = fs.readFileSync(SEED, "utf8");
  const rel = path.relative(ROOT, SEED);
  return [...src.matchAll(/(?:Title__c|Description__c) = '([^']*)'/g)].map(
    (m) => ({ source: rel, text: clean(m[1]) })
  );
}

/** Every alumni-facing string, de-duplicated per source. */
function extract() {
  const seen = new Set();
  return [...listLwc(), ...listReadings(), ...listApex(), ...listSeed()].filter(
    (i) => {
      const key = i.source + "\u0000" + i.text;
      if (seen.has(key)) {
        return false;
      }
      seen.add(key);
      return true;
    }
  );
}

function report(items) {
  const rows = items.map((i) => ({
    ...i,
    sentence: i.partial ? words(i.text).length >= 6 : isSentence(i.text),
    ...grade(i.text)
  }));
  const graded = rows.filter((r) => r.sentence);
  const sum = (k) => graded.reduce((n, r) => n + r[k], 0);
  const W = sum("words");
  const S = sum("sentences");
  const Y = sum("syllables");
  const overall = W ? 0.39 * (W / S) + 11.8 * (Y / W) - 15.59 : 0;
  const mean = graded.length
    ? graded.reduce((n, r) => n + r.grade, 0) / graded.length
    : 0;
  const over = graded.filter((r) => r.grade > TARGET_STRING);
  return {
    strings: rows.length,
    graded: graded.length,
    overall: Math.round(overall * 100) / 100,
    mean: Math.round(mean * 100) / 100,
    wordsPerSentence: S ? Math.round((W / S) * 10) / 10 : 0,
    over,
    rows
  };
}

function main(argv) {
  const r = report(extract());
  if (argv.includes("--json")) {
    process.stdout.write(JSON.stringify(r, null, 2) + "\n");
  } else {
    const show = argv.includes("--all") ? r.rows : r.over;
    for (const row of show) {
      const g = row.sentence ? row.grade.toFixed(1).padStart(5) : "    -";
      process.stdout.write(`${g}  ${row.source}\n       ${row.text}\n`);
    }
    process.stdout.write(
      [
        "",
        `Strings found:            ${r.strings}`,
        `Graded (sentences):       ${r.graded}`,
        `Overall grade (pooled):   ${r.overall.toFixed(2)}  (target <= ${TARGET_OVERALL})`,
        `Mean per-string grade:    ${r.mean.toFixed(2)}  (target <= ${TARGET_OVERALL})`,
        `Words per sentence:       ${r.wordsPerSentence}  (target <= ${TARGET_SENTENCE_WORDS})`,
        `Strings above grade ${TARGET_STRING}:  ${r.over.length}`,
        ""
      ].join("\n")
    );
  }
  const ok =
    r.over.length === 0 &&
    r.overall <= TARGET_OVERALL &&
    r.mean <= TARGET_OVERALL &&
    r.wordsPerSentence <= TARGET_SENTENCE_WORDS;
  return argv.includes("--check") && !ok ? 1 : 0;
}

module.exports = {
  grade,
  syllables,
  words,
  sentenceCount,
  isSentence,
  extract,
  report
};

if (require.main === module) {
  process.exitCode = main(process.argv.slice(2));
}
