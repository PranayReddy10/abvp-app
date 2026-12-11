import { useSyncExternalStore } from 'react'
import { PHRASES } from './phrases'

/**
 * Website languages: English, Hindi and Telugu, like the app.
 *
 * The pages are written in English. Instead of touching every page, this swaps the
 * website's own words on screen for the chosen language: text, placeholders, labels
 * and tooltips that exactly match a known phrase. What people write (posts, names,
 * messages) never matches a whole phrase, and anything inside translate="no" is left
 * alone. Going back to English puts the original words back.
 */
export type Lang = 'en' | 'hi' | 'te'
export const LANGS: { code: Lang; label: string; short: string }[] = [
  { code: 'en', label: 'English', short: 'EN' },
  { code: 'hi', label: 'हिंदी', short: 'हि' },
  { code: 'te', label: 'తెలుగు', short: 'తె' },
]

const KEY = 'abvp.lang'
const ATTRS = ['placeholder', 'aria-label', 'title', 'alt'] as const
const SKIP = new Set(['SCRIPT', 'STYLE', 'TEXTAREA', 'CODE', 'PRE', 'NOSCRIPT'])

function initial(): Lang {
  try {
    const v = localStorage.getItem(KEY)
    if (v === 'en' || v === 'hi' || v === 'te') return v
  } catch { /* storage blocked */ }
  return 'en'
}

let lang: Lang = initial()
const listeners = new Set<() => void>()

export function getLang() { return lang }

export function setLang(l: Lang) {
  if (l === lang) return
  lang = l
  try { localStorage.setItem(KEY, l) } catch { /* storage blocked */ }
  apply()
  listeners.forEach((f) => f())
}

export function useLang(): Lang {
  return useSyncExternalStore((f) => { listeners.add(f); return () => listeners.delete(f) }, getLang, getLang)
}

/** The phrase in the current language; unknown text comes back unchanged. */
export function t(s: string): string {
  if (lang === 'en' || !s) return s
  const core = s.trim()
  const hit = PHRASES[core] ?? PHRASES[core.replace(/\s+/g, ' ')]
  if (!hit) return s
  const out = hit[lang === 'hi' ? 0 : 1]
  // Keep the spaces around the words, so "Helpline " + number still reads right.
  const lead = s.slice(0, s.length - s.trimStart().length)
  const tail = s.slice(s.trimEnd().length)
  return lead + out + tail
}

// What was on screen before we changed it, so English can be put back
// and React's own updates are noticed.
const texts = new WeakMap<Text, { orig: string; shown: string }>()
const attrs = new WeakMap<Element, Map<string, { orig: string; shown: string }>>()

function skipped(el: Element | null): boolean {
  if (!el) return true
  if (SKIP.has(el.tagName)) return true
  return !!el.closest('[translate="no"],[contenteditable="true"]')
}

function doText(n: Text) {
  const v = n.nodeValue ?? ''
  const seen = texts.get(n)
  // Our own earlier change: nothing new.
  if (seen && v === seen.shown && lang !== 'en') {
    const want = t(seen.orig)
    if (want === v) return
  }
  const orig = seen && v === seen.shown ? seen.orig : v
  if (!/[A-Za-z]/.test(orig)) return
  if (skipped(n.parentElement)) return
  const next = t(orig)
  texts.set(n, { orig, shown: next })
  if (next !== v) n.nodeValue = next
}

function doAttrs(el: Element) {
  if (skipped(el)) return
  for (const a of ATTRS) {
    const v = el.getAttribute(a)
    if (v == null) continue
    let m = attrs.get(el)
    const seen = m?.get(a)
    const orig = seen && v === seen.shown ? seen.orig : v
    if (!/[A-Za-z]/.test(orig)) continue
    const next = t(orig)
    if (!m) { m = new Map(); attrs.set(el, m) }
    m.set(a, { orig, shown: next })
    if (next !== v) el.setAttribute(a, next)
  }
}

function walk(root: Node) {
  if (root.nodeType === Node.TEXT_NODE) { doText(root as Text); return }
  if (root.nodeType !== Node.ELEMENT_NODE) return
  doAttrs(root as Element)
  const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT)
  for (let n = w.nextNode(); n; n = w.nextNode()) {
    if (n.nodeType === Node.TEXT_NODE) doText(n as Text)
    else doAttrs(n as Element)
  }
}

let busy = false
function apply() {
  document.documentElement.lang = lang === 'en' ? 'en-IN' : lang
  document.documentElement.dataset.lang = lang
  busy = true
  try { walk(document.body) } finally { busy = false }
}

/** Starts the translator; call once before the app renders. */
export function initI18n() {
  if (typeof window === 'undefined' || typeof MutationObserver === 'undefined') return
  const obs = new MutationObserver((list) => {
    if (busy) return
    busy = true
    try {
      for (const m of list) {
        if (m.type === 'characterData') doText(m.target as Text)
        else if (m.type === 'attributes') doAttrs(m.target as Element)
        else m.addedNodes.forEach(walk)
      }
    } finally {
      obs.takeRecords() // our own changes
      busy = false
    }
  })
  const start = () => {
    apply()
    obs.observe(document.body, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: [...ATTRS] })
  }
  if (document.body) start()
  else document.addEventListener('DOMContentLoaded', start, { once: true })

  // Pop-up questions ("Delete this post?") too.
  const c = window.confirm.bind(window)
  const a = window.alert.bind(window)
  window.confirm = (msg?: string) => c(msg == null ? msg : t(String(msg)))
  window.alert = (msg?: string) => a(msg == null ? msg : t(String(msg)))
}
