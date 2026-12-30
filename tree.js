// Tree Questioning: a chat where any answer can start a branch. Shared by Margin's reader and Carrel.
// Loaded as a plain script (globalThis.MarginTree) and by tools/tree.test.mjs through require().
//
// A turn is {role, content, id?, parent?, quote?}. A user turn's parent is the id of the assistant turn it was
// asked from (null: asked from the root); an assistant turn's parent is its user turn. The root is not a turn:
// it is whatever the chat hangs from (a concept's explanation, a box on a PDF page).
(function (root) {
  "use strict";

  // ---------- pure logic ----------

  // Old turns carry no id. They read as a straight line: the k-th old turn (in stored order) gets id "L<k>" and
  // the turn just before it as parent. Nothing is written back, so ids never shift when more old turns follow.
  function readTurns(turns) {
    let k = 0, prev = null;
    return (turns || []).map((t) => {
      const out = { ...t };
      if (!t.id) { out.id = "L" + k++; out.parent = prev; }
      else if (t.parent === undefined) out.parent = null;
      prev = out.id;
      return out;
    });
  }

  // Nodes are exchanges: a question and its answer. An answer whose question is missing (odd old data) is a node
  // of its own with q = null, so nothing saved is ever hidden.
  function build(turns) {
    const list = readTurns(turns), byId = new Map(list.map((t) => [t.id, t]));
    const nodes = new Map(), nodeOf = new Map(), order = [];
    for (const t of list) if (t.role === "user") {
      const n = { id: t.id, q: t, a: null, parent: null, from: t.parent };
      nodes.set(n.id, n); nodeOf.set(t.id, n); order.push(n);
    }
    for (const t of list) if (t.role !== "user") {
      const u = byId.get(t.parent), n = u && u.role === "user" ? nodeOf.get(u.id) : null;
      if (n && !n.a) { n.a = t; nodeOf.set(t.id, n); continue; }
      const m = { id: t.id, q: null, a: t, parent: null, from: t.parent };
      nodes.set(m.id, m); nodeOf.set(t.id, m); order.push(m);
    }
    for (const n of order) { const p = n.from == null ? null : nodeOf.get(n.from); n.parent = p && p !== n ? p.id : null; }
    const pos = new Map(list.map((t, i) => [t.id, i]));
    order.sort((a, b) => pos.get(a.id) - pos.get(b.id));
    const kidsOf = new Map();
    for (const n of order) { const k = n.parent; if (!kidsOf.has(k)) kidsOf.set(k, []); kidsOf.get(k).push(n); }

    const kids = (id) => kidsOf.get(id == null ? null : id) || [];
    function path(id) {   // root-most first; a broken parent chain stops at the root
      const out = [], seen = new Set();
      for (let n = nodes.get(id); n && !seen.has(n.id); n = nodes.get(n.parent)) { seen.add(n.id); out.unshift(n); }
      return out;
    }
    // The turns sent to Claude when asking from node id (null: from the root). Siblings never appear.
    const pathTurns = (id) => (id == null ? [] : path(id).flatMap((n) => [n.q, n.a].filter(Boolean)));
    const size = (id) => kids(id).reduce((s, k) => s + size(k.id), id == null ? 0 : 1);
    return { turns: list, nodes, kids, path, pathTurns, size, get: (id) => nodes.get(id) || null };
  }

  const newId = () => "t" + Date.now().toString(36) + Math.random().toString(36).slice(2, 6);

  // What Claude reads when the question is about a selected passage. The quote is not saved into content.
  function withQuote(question, quote) {
    return quote ? 'About this passage of your answer: "' + String(quote).trim() + '"\n\n' + question : question;
  }

  // ---------- the view (browser only) ----------
  // view(opts) -> { el, draw(tree), setFocus(id), liveEl(id), focus }. opts:
  //   look() -> "nested" | "side";  root(): Element for the root (the host keeps it);
  //   rootTitle: label of the root in the trail and map;  foldRoot: the root's branches always fold;
  //   answer(turn): Element showing a saved answer (cached here per turn);
  //   tools(node): extra buttons under an answer;  quick: [[label, question], ...];
  //   ask(parentId, question, quote, mod);  retry(node);  canAsk(): bool;  placeholder: text in an ask box;
  //   state(node): "running" | "queued" | "";  focus: id or null at start;  onFocus(id);
  //   optional: text(el, s) draws a question or label (default: plain text); noAnswer(node): why a question has
  //   no answer; stop(node): a Stop button under a running answer.
  //   dock: an Element that holds the one ask box, under the chat as in any chat app, instead of an ask box under
  //   the answer in focus. It asks from the answer in focus (a follow-up) unless a "Branch here" button under another
  //   answer (branchLabel(id), id null for the root) or a selected passage picked another; a line above the box says
  //   which. emptyQuestion(id): what an empty box asks from there (none: an empty box asks nothing).
  const plain = (el, s) => { el.textContent = s; };
  function view(opts) {
    css();
    const el = h("div", "tq");
    let tree = build([]), focus = opts.focus || null, asking = null, quote = null;
    const dock = opts.dock || null;
    const open = new Set(), cache = new Map(), live = new Map();
    const key = (id) => (id == null ? "@root" : id);   // which ask box is open; the root has no id
    let seeded = false;
    const cur = () => (focus && tree.get(focus) ? focus : null);   // a saved focus waits until its turns load

    function answerEl(t) {
      const key = t.id + ":" + (t.content || "").length + ":" + ((t.figures || []).length);
      let c = cache.get(t.id);
      if (!c || c.key !== key) { c = { key, el: opts.answer(t) }; c.el.classList.add("tq-ans"); cache.set(t.id, c); }
      c.el.dataset.tq = t.id;
      return c.el;
    }
    function userEl(n) {
      const u = h("div", "tq-user");
      if (n.q.quote) u.append(h("span", "tq-quote", "«" + n.q.quote + "»"));
      const t = h("span"); (opts.text || plain)(t, n.q.content || ""); u.append(t);
      return u;
    }
    function label(n) {
      const l = h("span", "tq-ql");
      if (n.q && n.q.quote) l.append(h("span", "tq-q2", "«" + n.q.quote + "» "));
      const t = h("span"); (opts.text || plain)(t, n.q ? n.q.content || "(no question)" : "(answer)"); l.append(t);
      return l;
    }
    const count = (n) => { const c = tree.size(n.id); return h("span", "tq-cnt", c + (c === 1 ? " question" : " questions")); };

    function askForm(id) {
      const f = h("form", "tq-ask"), ta = h("textarea"), send = btn("tq-btn primary", "Ask");
      if (asking === key(id) && quote) f.append(h("span", "tq-quote", "«" + quote + "»"));
      ta.rows = 1; ta.placeholder = asking === key(id) && quote ? "Ask about this passage…"
        : (typeof opts.placeholder === "function" ? opts.placeholder(id) : opts.placeholder) || "Ask from here…";
      ta.setAttribute("aria-label", "Ask a question from this answer");
      const go = (mod) => {   // mod: ⌘ or Ctrl was held (Margin asks for a plot then)
        const q = ta.value.trim() || (opts.emptyQuestion && opts.emptyQuestion(id)) || ""; if (!q) return;
        const qt = asking === key(id) ? quote : null;
        ta.value = ""; asking = quote = null;
        opts.ask(id, q, qt, !!mod);
      };
      ta.onkeydown = (e) => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); go(e.metaKey || e.ctrlKey); } };
      f.onsubmit = (e) => { e.preventDefault(); go(); };
      const row = h("div", "tq-row", send);
      if (asking === key(id)) { row.append(btn("tq-btn", "Cancel", () => { asking = quote = null; redraw(); })); setTimeout(() => ta.focus({ preventScroll: true })); }
      f.append(ta, row);
      return f;
    }
    // The buttons under an answer (or the root), and its ask box when open.
    function acts(id, node, formOpen) {
      if (dock) return dockActs(id, node);
      const out = [];
      if (opts.canAsk()) {
        const a = h("div", "tq-acts");
        for (const [l, q] of opts.quick || []) a.append(btn("tq-btn", l, () => opts.ask(id, q, null)));
        if (!formOpen && asking !== key(id)) a.append(btn("tq-btn go", "Ask from here", () => { asking = key(id); quote = null; redraw(); }));
        if (node && opts.tools) a.append(...opts.tools(node));
        out.push(a);
        if (formOpen || asking === key(id)) out.push(askForm(id));
      } else if (node && opts.tools) out.push(h("div", "tq-acts", ...opts.tools(node)));
      return out;
    }
    // With a dock: under the answer the box asks from, the quick buttons; under any other, a button that makes the
    // box ask from there instead. Never an ask box here.
    // The answer in focus, or the nearest one above it when it has none (a failed ask): a box asking from a node with
    // no answer would ask nothing.
    const target = () => {
      if (asking != null) return asking === "@root" ? null : asking;
      let n = cur() && tree.get(cur());
      while (n && !n.a) n = n.parent != null ? tree.get(n.parent) : null;
      return n ? n.id : null;
    };
    function dockActs(id, node) {
      const a = h("div", "tq-acts");
      if (opts.canAsk()) {
        if (target() === id) { if (id != null) for (const [l, q] of opts.quick || []) a.append(btn("tq-btn", l, () => opts.ask(id, q, null))); }
        else if (id != null || tree.kids(null).length) a.append(btn("tq-btn go", opts.branchLabel ? opts.branchLabel(id) : "Ask from here", () => {
          asking = key(id); quote = null; redraw(); dockBox.ta.focus({ preventScroll: true });
        }));
      }
      if (node && opts.tools) a.append(...opts.tools(node));
      return a.childNodes.length ? [a] : [];
    }
    // The dock's box is made once, so what is typed survives every redraw; only the line above it is redrawn.
    let dockBox = null;
    function drawDock() {
      if (!dockBox) {
        const f = h("form", "tq-ask tq-dockform"), ta = h("textarea"), send = btn("tq-btn primary", "Ask"), line = h("div", "tq-target");
        ta.rows = 1; ta.setAttribute("aria-label", "Ask a question");
        const go = () => {
          if (!opts.canAsk()) return;
          const id = target(), q = ta.value.trim() || (opts.emptyQuestion && opts.emptyQuestion(id)) || "";
          if (!q) return;
          const qt = quote;
          ta.value = ""; asking = quote = null;
          opts.ask(id, q, qt, false);
          redraw();
        };
        ta.onkeydown = (e) => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); go(); } };
        send.onclick = (e) => { e.preventDefault(); go(); };
        f.onsubmit = (e) => { e.preventDefault(); go(); };
        f.append(line, h("div", "tq-row", ta, send));
        dock.replaceChildren(f);
        dockBox = { f, ta, send, line };
      }
      const id = target(), { ta, send, line } = dockBox, ok = opts.canAsk();
      ta.disabled = send.disabled = !ok;
      ta.placeholder = quote ? "Ask about this passage…" : (typeof opts.placeholder === "function" ? opts.placeholder(id) : opts.placeholder) || "Ask…";
      line.replaceChildren();
      const picked = asking != null && target() !== cur();
      if (quote || picked) {
        const n = id != null && tree.get(id);
        line.append(h("span", "tq-tl", quote ? "«" + quote + "»" : n ? "Branch from: " + short(n) : (opts.rootLine || "A new question")),
          btn("tq-x", "×", () => { asking = quote = null; redraw(); }));
        line.lastChild.setAttribute("aria-label", "Back to the latest answer");
      }
      line.hidden = !line.childNodes.length;
    }

    // A node's own question and answer (or its waiting state).
    function body(n, skipQ, formOpen) {
      const out = [];
      if (n.q && !skipQ) out.push(h("div", "tq-top", userEl(n)));
      const st = opts.state(n);
      if (n.a) { out.push(answerEl(n.a)); out.push(...acts(n.id, n, formOpen)); }
      else if (st) {
        let l = live.get(n.id);
        if (!l) { l = h("div", "tq-ans tq-live"); live.set(n.id, l); }
        if (st === "queued") l.replaceChildren(h("p", "tq-note", "Queued: starts when the answer in progress finishes."));
        else if (!l.childNodes.length || l.querySelector(":scope > .tq-note")) l.replaceChildren(h("p", "tq-note", "Thinking…"));
        out.push(l);
        if (st === "running" && opts.stop) out.push(h("div", "tq-acts", btn("tq-btn", "Stop", () => opts.stop(n))));
      } else {
        const r = h("div", "tq-note err", ((opts.noAnswer && opts.noAnswer(n)) || "No answer yet.") + " ");
        if (opts.canAsk()) r.append(btn("tq-btn", "Retry", () => opts.retry(n)));
        out.push(r);
      }
      return out;
    }

    // Nested look: one follow-up continues flat, two or more fold into rows.
    function nested(n, skipQ) {
      // tq-turn: one question with its answer, without the follow-ups, so a host can keep the question in sight (sticky) while it is read
      const w = h("div", "tq-node", h("div", "tq-turn", ...body(n, skipQ, n.id === cur())));   // the answer in focus keeps its ask box open
      w.dataset.node = n.id;
      w.append(...children(n.id, false));
      return w;
    }
    function children(id, fold) {
      const ks = tree.kids(id);
      if (ks.length === 1 && !fold) return [nested(ks[0])];
      return ks.length ? [h("div", "tq-branches", ...ks.map(branch))] : [];
    }
    function branch(k) {
      const d = h("details", "tq-branch", h("summary", "", label(k), count(k)));
      d.dataset.node = k.id;
      d.open = open.has(k.id);
      d.addEventListener("toggle", () => {
        if (d.open === open.has(k.id)) return;   // our own redraw
        if (d.open) { open.add(k.id); if (!d.lastChild || d.lastChild.tagName === "SUMMARY") d.append(nested(k, true)); setFocus(k.id, true); }
        else open.delete(k.id);
      });
      if (d.open) d.append(nested(k, true));      // folded rows are built when opened
      return d;
    }
    function lookNested() {
      const w = h("div", "tq-node tq-rootnode", opts.root());
      w.append(...acts(null, null, cur() == null), ...children(null, !!opts.foldRoot));
      return w;
    }

    // Side by side: the answer you branch from on the left, the branch on the right.
    function lookSide() {
      const f = focus && tree.get(focus), left = f ? tree.get(f.parent) : null;
      const crumbs = h("div", "tq-crumbs");
      if (f) crumbs.append(btn("", opts.rootTitle || "Start", () => setFocus(null)));
      for (const n of f ? tree.path(f.id) : []) crumbs.append(" › ", btn("", short(n), () => setFocus(n.id)));
      const col = (n, sel) => {
        const c = h("div", "tq-col");
        if (!n) c.append(opts.root(), ...acts(null, null, !f));   // the root carries its own heading
        else { c.append(h("div", "tq-mono", n === f ? "Branch" : "You branch from"), ...body(n, false, n === f)); c.dataset.node = n.id; }
        const ks = tree.kids(n ? n.id : null);
        if (ks.length) c.append(h("div", "tq-blist", h("div", "tq-mono", "Branches from this answer"),
          ...ks.map((k) => { const b = btn(k.id === sel ? "on" : "", "", () => setFocus(k.id)); b.append(label(k), count(k)); return b; })));
        return c;
      };
      const right = f ? col(f, null) : h("div", "tq-col tq-empty", "Pick a branch, or ask from the answer. The branch opens here.");
      return h("div", "tq-side", crumbs, h("div", "tq-cols", col(left, f ? f.id : null), right));
    }

    function redraw() {
      opts.root().dataset.tqRoot = "1";
      const side = opts.look() === "side";
      el.replaceChildren(side ? lookSide() : lookNested());
      el.classList.toggle("tq-wide", side);
      if (dock) drawDock();
    }
    function setFocus(id, quiet) {
      focus = id && tree.get(id) ? id : null;
      for (const n of focus ? tree.path(focus) : []) open.add(n.id);
      asking = quote = null;
      if (opts.onFocus) opts.onFocus(focus);
      if (!quiet) { redraw(); scrollToFocus(); }
    }
    function scrollToFocus() {
      const t = cur() && el.querySelector('[data-node="' + CSS.escape(focus) + '"]');
      if (t) requestAnimationFrame(() => t.scrollIntoView({ block: "nearest" }));
    }
    const short = (n) => (n.q ? (n.q.quote ? "«" + n.q.quote + "» " : "") + (n.q.content || "") : "(answer)");

    // Select words inside an answer: a floating button opens that answer's ask box with the passage quoted.
    // selectionchange too: on a touch screen the selection settles after the finger lifts.
    let selTimer = null;
    document.addEventListener("selectionchange", () => { clearTimeout(selTimer); selTimer = setTimeout(onSelect, 300); });
    el.addEventListener("pointerup", () => setTimeout(onSelect));
    function onSelect() {
      const sel = getSelection(), text = sel && sel.toString().trim();
      if (!text) return hideSel();
      const a = sel.anchorNode && sel.anchorNode.parentElement && sel.anchorNode.parentElement.closest(".tq-ans[data-tq], [data-tq-root]");
      if (!a || !el.contains(a)) return;   // another view's selection, or not in an answer
      if (!opts.canAsk()) return hideSel();
      const n = a.dataset.tqRoot ? { id: "@root" } : [...tree.nodes.values()].find((x) => x.a && x.a.id === a.dataset.tq);
      if (!n) return hideSel();
      const r = sel.getRangeAt(0).getBoundingClientRect(), b = selBtn();
      b.hidden = false; b.style.left = Math.max(8, r.left) + "px"; b.style.top = r.bottom + 6 + "px";
      b.onclick = () => {
        asking = n.id; quote = text.slice(0, 300); hideSel(); sel.removeAllRanges(); redraw();
        if (dock) dockBox.ta.focus({ preventScroll: true });
      };
    }

    return {
      el,
      get focus() { return cur(); },
      draw(turns) {
        tree = build(turns);
        if (!seeded && focus && tree.get(focus)) { seeded = true; for (const n of tree.path(focus)) open.add(n.id); }
        for (const id of [...live.keys()]) if (!opts.state(tree.get(id) || { id })) live.delete(id); redraw(); return tree; },
      redraw,
      setFocus,
      tree: () => tree,
      // where the host streams a running answer; stays the same element across redraws
      liveEl(id) { return live.get(id) || null; },
      map(go) { return mapEl(tree, cur(), go || setFocus, opts.rootTitle); },
    };
  }

  // The whole tree as an outline; the path to the focus is marked. go(id) puts a node in focus (null: the root).
  function mapEl(tree, focus, go, rootTitle, rootId) {
    const on = new Set(focus ? tree.path(focus).map((n) => n.id) : []);
    const item = (n) => {
      const b = btn(on.has(n.id) ? "on" : "", (n.q && n.q.quote ? "«" + n.q.quote + "» " : "") + (n.q ? n.q.content : "(answer)"), () => go(n.id));
      if (n.id === focus) b.classList.add("cur");
      b.title = b.textContent;
      const li = h("li", "", b), ks = tree.kids(n.id);
      if (ks.length) li.append(h("ul", "", ...ks.map(item)));
      return li;
    };
    const top = btn(focus ? "on" : "on cur", rootTitle || "Start", () => go(null));
    if (rootId) top.dataset.root = rootId;
    return h("div", "tq-map", h("ul", "", h("li", "", top, h("ul", "", ...tree.kids(null).map(item)))));
  }

  // ---------- small DOM helpers ----------
  function h(tag, cls, ...kids) {
    const e = document.createElement(tag); if (cls) e.className = cls;
    for (const k of kids) if (k != null) e.append(typeof k === "string" ? document.createTextNode(k) : k);
    return e;
  }
  function btn(cls, text, fn) { const b = h("button", cls, text); b.type = "button"; if (fn) b.onclick = fn; return b; }
  let sb = null;
  function selBtn() {
    if (!sb) {
      sb = btn("tq-btn primary tq-selask", "Ask about this"); sb.hidden = true;
      sb.onpointerdown = (e) => e.preventDefault();   // keep the selection
      document.body.append(sb);
      document.addEventListener("pointerdown", (e) => { if (e.target !== sb) hideSel(); });
    }
    return sb;
  }
  function hideSel() { if (sb) sb.hidden = true; }

  // Colours come from the host: Carrel's --surface/--accent…, Margin's --card/--accent….
  let styled = false;
  function css() {
    if (styled) return; styled = true;
    const s = document.createElement("style");
    s.textContent = `
.tq { --tq-bg: var(--surface, var(--card, #fff)); display: flex; flex-direction: column; gap: 10px; min-width: 0; }
.tq-node, .tq-turn { display: flex; flex-direction: column; gap: 10px; min-width: 0; }
.tq-top { display: flex; }
.tq-user { margin-left: auto; width: fit-content; max-width: 90%; background: var(--accent-soft); border-radius: 10px 10px 2px 10px; padding: 8px 12px; white-space: pre-wrap; overflow-wrap: anywhere; }
.tq-quote { display: block; font-style: italic; color: var(--muted); border-left: 2px solid var(--accent); padding-left: 8px; margin-bottom: 4px; white-space: normal; }
.tq-acts { display: flex; flex-wrap: wrap; gap: 6px; }
.tq-btn { border: 1px solid var(--line); background: var(--tq-bg); color: inherit; border-radius: 8px; padding: 4px 10px; font: inherit; font-size: 13px; cursor: pointer; }
.tq-btn.primary { background: var(--accent); border-color: var(--accent); color: var(--on-accent, #fff); }
.tq-btn.go { color: var(--accent); border-color: var(--accent); }
.tq-ask { display: flex; flex-direction: column; gap: 6px; margin: 0; }
.tq-ask textarea { width: 100%; min-height: 42px; resize: vertical; border: 1px solid var(--line); border-radius: 8px; padding: 7px 10px; background: var(--tq-bg); color: inherit; font: inherit; }
.tq-row { display: flex; gap: 6px; }
.tq-note { color: var(--muted); font-size: 13px; margin: 0; }
.tq-note.err { color: var(--danger); }
.tq-branches { display: flex; flex-direction: column; gap: 4px; border-left: 2px solid var(--line); margin-left: 4px; padding-left: 10px; }
details.tq-branch > summary { cursor: pointer; padding: 5px 8px; border-radius: 8px; display: flex; gap: 8px; align-items: baseline; list-style: none; }
details.tq-branch > summary::-webkit-details-marker { display: none; }
details.tq-branch > summary::before { content: "▸"; color: var(--muted); }
details.tq-branch[open] > summary::before { content: "▾"; }
details.tq-branch > summary:hover { background: var(--accent-soft); }
details.tq-branch > .tq-node { padding: 6px 0 10px 8px; }
.tq-ql { flex: 1; font-weight: 500; min-width: 0; overflow-wrap: anywhere; }
.tq-q2 { font-style: italic; font-weight: 400; color: var(--muted); }
.tq-cnt { color: var(--muted); font-size: 12px; white-space: nowrap; }
.tq-mono { font-size: 12px; letter-spacing: .06em; text-transform: uppercase; color: var(--muted); }
.tq-crumbs { display: flex; flex-wrap: wrap; gap: 4px; align-items: center; color: var(--muted); }
.tq-crumbs button { border: 0; background: none; color: var(--accent); padding: 2px 4px; text-align: left; font: inherit; cursor: pointer; max-width: 22em; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.tq-cols { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 14px; align-items: start; }
.tq-col { display: flex; flex-direction: column; gap: 10px; min-width: 0; background: var(--tq-bg); border: 1px solid var(--line); border-radius: 10px; padding: 12px 14px; max-height: calc(100vh - 120px); overflow: auto; }
.tq-empty { color: var(--muted); border-style: dashed; }
.tq-blist { display: flex; flex-direction: column; gap: 4px; border-top: 1px solid var(--line); padding-top: 10px; }
.tq-blist button { display: flex; gap: 8px; align-items: baseline; text-align: left; border: 1px solid var(--line); background: var(--tq-bg); color: inherit; border-radius: 8px; padding: 5px 10px; font: inherit; cursor: pointer; }
.tq-blist button.on { border-color: var(--accent); background: var(--accent-soft); }
.tq-map { overflow: hidden; }
.tq-map ul { list-style: none; margin: 0; padding-left: 12px; border-left: 1px solid var(--line); }
.tq-map > ul { padding-left: 0; border: 0; }
.tq-map button { display: block; width: 100%; text-align: left; border: 0; background: none; color: var(--muted); padding: 3px 8px; border-radius: 6px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; font: inherit; font-size: 13px; cursor: pointer; }
.tq-map button::before { content: "○  "; }
.tq-map button.on { color: var(--ink); font-weight: 600; }
.tq-map button.on::before { content: "●  "; }
.tq-map button.cur { background: var(--accent); color: var(--on-accent, #fff); }
.tq-selask { position: fixed; z-index: 80; box-shadow: 0 2px 10px rgba(0,0,0,.25); }
.tq-selask[hidden] { display: none; }
@media (max-width: 720px) { .tq-cols { grid-template-columns: minmax(0, 1fr); } }`;
    document.head.append(s);
  }

  const api = { readTurns, build, newId, withQuote, view, mapEl, dock: true };   // dock: the view takes opts.dock
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  root.MarginTree = api;
})(typeof globalThis !== "undefined" ? globalThis : this);
