// DataGrid — the table behind every list in the UI (spec 016).
//
// The server sends ready cells in data-columns / data-rows (PigeonWeb.Grid);
// this hook only orders, filters, virtualises, selects and exports them.
// All text goes in with textContent, so event data can never become markup.
import {downloadXlsx} from "./xlsx"

const OVERSCAN = 8
const MIN_W = 64
const MAX_W = 900
const collator = new Intl.Collator("uk", {numeric: true, sensitivity: "base"})
const reduceMotion = () => matchMedia("(prefers-reduced-motion: reduce)").matches

// ---------- tiny DOM helpers ----------
const h = (tag, attrs = {}, ...kids) => {
  const el = document.createElement(tag)
  for (const [k, v] of Object.entries(attrs)) {
    if (v == null || v === false) continue
    if (k === "class") el.className = v
    else if (k === "text") el.textContent = v
    else if (k.startsWith("on")) el.addEventListener(k.slice(2), v)
    else if (k === "style") Object.assign(el.style, v)
    else el.setAttribute(k, v === true ? "" : v)
  }
  for (const kid of kids.flat(Infinity)) if (kid != null) el.append(kid)
  return el
}
const svg = (path, cls = "dg-ico") => {
  const s = document.createElementNS("http://www.w3.org/2000/svg", "svg")
  s.setAttribute("viewBox", "0 0 20 20")
  s.setAttribute("class", cls)
  s.setAttribute("aria-hidden", "true")
  const p = document.createElementNS("http://www.w3.org/2000/svg", "path")
  p.setAttribute("d", path)
  s.append(p)
  return s
}
const ICON = {
  search: "M8.5 3a5.5 5.5 0 1 0 3.4 9.8l3.6 3.7 1.1-1.1-3.7-3.6A5.5 5.5 0 0 0 8.5 3Zm0 1.6a3.9 3.9 0 1 1 0 7.8 3.9 3.9 0 0 1 0-7.8Z",
  filter: "M3 4.5h14l-5.3 6.2v4.6l-3.4 1.7v-6.3L3 4.5Z",
  cols: "M3 4h4v12H3V4Zm5 0h4v12H8V4Zm5 0h4v12h-4V4Z",
  excel: "M4 3h8l4 4v10H4V3Zm7 1.5V8h3.5M6.5 10l2 3-2 3h1.6l1.2-2 1.2 2h1.6l-2-3 2-3h-1.6l-1.2 2-1.2-2H6.5Z",
  copy: "M7 3h8v10H7V3Zm-2 3H4v11h8v-1",
  x: "M5.5 4.4 10 8.9l4.5-4.5 1.1 1.1-4.5 4.5 4.5 4.5-1.1 1.1-4.5-4.5-4.5 4.5-1.1-1.1 4.5-4.5-4.5-4.5 1.1-1.1Z",
  chevron: "M7.2 4.6 12.6 10l-5.4 5.4-1.1-1.1L10.4 10 6.1 5.7l1.1-1.1Z",
  up: "M10 5.5 15 11H5l5-5.5Z",
  grip: "M7 5h2v2H7V5Zm4 0h2v2h-2V5ZM7 9h2v2H7V9Zm4 0h2v2h-2V9Zm-4 4h2v2H7v-2Zm4 0h2v2h-2v-2Z",
  eye: "M10 5c4 0 7 5 7 5s-3 5-7 5-7-5-7-5 3-5 7-5Zm0 2.5a2.5 2.5 0 1 0 0 5 2.5 2.5 0 0 0 0-5Z",
  expand: "M4 7h12v1.6H4V7Zm0 4.4h12V13H4v-1.6ZM9.2 2.5h1.6v15H9.2v-15Z",
}

const json = (el, attr, fallback) => {
  try { return JSON.parse(el.getAttribute(attr) || "") } catch { return fallback }
}
const textOf = (cell) => (cell ? `${cell.v ?? ""} ${cell.sub ?? ""}` : "")
const keyOf = (cell) => (cell == null ? null : cell.s ?? (cell.v === "—" ? null : cell.v))
const isNum = (v) => typeof v === "number" && Number.isFinite(v)

// One floating host for the bulk bars of all grids on the page.
const bulkHost = () => {
  let host = document.getElementById("dg-bulk-host")
  if (!host) {
    host = h("div", {id: "dg-bulk-host", class: "dg-bulk-host", "aria-live": "polite"})
    document.body.append(host)
  }
  return host
}

export const DataGrid = {
  mounted() {
    this.ui = this.el.querySelector(".dg-ui")
    this.query = ""
    this.filters = {}
    this.filtersOpen = false
    this.selected = new Set()
    this.anchor = null
    this.onlySelected = false
    this.fresh = new Map()
    this.nestH = new Map()
    this.rowEls = new Map()
    this.nestEls = new Map()
    this.read(true)
    this.state = this.loadState()
    this.expanded = new Set(json(this.el, "data-open", []))
    this.build()
    this.refresh()
    const first = [...this.expanded][0]
    if (first != null) requestAnimationFrame(() => this.scrollToRow(first))

    this.handleEvent(`grid:${this.el.id}`, ({upsert, append}) => {
      const byId = new Map(this.rows.map((r) => [r.id, r]))
      for (const r of upsert || []) {
        if (JSON.stringify(byId.get(r.id)) !== JSON.stringify(r)) this.fresh.set(r.id, Date.now())
        byId.set(r.id, r)
      }
      for (const r of append || []) if (!byId.has(r.id)) byId.set(r.id, r)
      this.rows = [...byId.values()]
      this.refresh()
      this.scheduleFreshCleanup()
    })
  },

  updated() {
    const raw = this.el.getAttribute("data-rows") + this.el.getAttribute("data-columns")
    if (raw === this.raw) return // other assigns changed; pushed rows stay
    const before = new Map(this.rows.map((r) => [r.id, JSON.stringify(r)]))
    this.read(false)
    if (before.size) {
      for (const r of this.rows) if (before.get(r.id) !== JSON.stringify(r)) this.fresh.set(r.id, Date.now())
    }
    const open = json(this.el, "data-open", [])
    for (const id of open) this.expanded.add(id)
    this.state = this.mergeState(this.state)
    this.rebuildHead()
    this.refresh()
    this.scheduleFreshCleanup()
  },

  destroyed() {
    this.ro?.disconnect()
    this.bulk?.remove()
    document.removeEventListener("keydown", this.onKey)
    document.removeEventListener("pointerdown", this.onOutside)
  },

  // ---------- data ----------
  read(first) {
    this.raw = this.el.getAttribute("data-rows") + this.el.getAttribute("data-columns")
    this.columns = json(this.el, "data-columns", [])
    this.rows = json(this.el, "data-rows", [])
    this.defaultSort = json(this.el, "data-sort", [])
    this.label = this.el.dataset.label || "Таблиця"
    this.file = this.el.dataset.file || this.el.id
    this.empty = this.el.dataset.empty || "Даних поки немає."
    this.nested = this.rows.some((r) => r.x && r.x.length)
    this.hasSub = this.rows.some((r) => Object.values(r.c || {}).some((c) => c.sub || c.bar != null))
    this.rowH = this.hasSub ? 58 : 46
    if (!first) {
      const ids = new Set(this.rows.map((r) => r.id))
      for (const id of [...this.selected]) if (!ids.has(id)) this.selected.delete(id)
    }
  },

  // Default widths shrink to fit the page, so a fresh grid needs no
  // horizontal scroll; widths the user set stay as they are.
  fitWidths(widths, hidden, saved) {
    const avail = this.el.clientWidth - 44 - (this.nested ? 40 : 0) - 32 // filler + scrollbar
    const auto = this.columns.filter((c) => !hidden[c.k] && saved[c.k] == null)
    const fixed = this.columns.filter((c) => !hidden[c.k] && saved[c.k] != null).reduce((s, c) => s + widths[c.k], 0)
    const sum = auto.reduce((s, c) => s + widths[c.k], 0)
    this.fitFor = this.el.clientWidth
    if (avail < 480 || sum + fixed <= avail || sum === 0) return
    const k = Math.max(0.6, (avail - fixed) / sum)
    // never narrower than the header label (grip + text + sort arrow)
    const min = (c) => Math.max(MIN_W + 8, Math.ceil(c.l.length * 7.6 + 58))
    for (const c of auto) widths[c.k] = Math.max(min(c), Math.floor(widths[c.k] * k))
    // the label minimums may overshoot: take the rest from the widest columns
    let over = fixed + auto.reduce((s, c) => s + widths[c.k], 0) - avail
    for (const c of [...auto].sort((a, b) => widths[b.k] - widths[a.k])) {
      if (over <= 0) break
      const cut = Math.min(over, widths[c.k] - min(c))
      if (cut > 0) { widths[c.k] -= cut; over -= cut }
    }
  },

  // Until the user changes the view, default widths follow the page width
  // (e.g. when the page scrollbar appears after the first paint).
  refitIfDefault() {
    if (this.state.custom || Math.abs(this.el.clientWidth - (this.fitFor || 0)) < 2) return
    const sort = this.state.sort
    this.state = this.mergeState({})
    this.state.sort = sort
    this.rebuildHead()
    this.refresh()
  },

  storageKey() { return `grid:${this.el.id}:v1` },

  loadState() {
    let saved = {}
    try { saved = JSON.parse(localStorage.getItem(this.storageKey()) || "{}") } catch {}
    return this.mergeState(saved)
  },

  mergeState(saved) {
    const keys = this.columns.map((c) => c.k)
    const order = (saved.order || []).filter((k) => keys.includes(k))
    for (const k of keys) if (!order.includes(k)) order.push(k)
    const widths = {}
    for (const c of this.columns) widths[c.k] = saved.widths?.[c.k] ?? c.w ?? 160
    const hidden = {}
    for (const c of this.columns) hidden[c.k] = saved.hidden?.[c.k] ?? !!c.hide
    this.fitWidths(widths, hidden, saved.widths || {})
    const sort = (saved.sort ?? this.defaultSort).filter(([k]) => keys.includes(k))
    return {order, widths, hidden, sort, custom: !!saved.custom}
  },

  saveState() {
    this.state.custom = true
    try { localStorage.setItem(this.storageKey(), JSON.stringify(this.state)) } catch {}
  },

  resetState() {
    try { localStorage.removeItem(this.storageKey()) } catch {}
    this.state = this.mergeState({})
    this.rebuildHead()
    this.refresh()
  },

  col(k) { return this.columns.find((c) => c.k === k) },
  visibleCols() { return this.state.order.filter((k) => !this.state.hidden[k]).map((k) => this.col(k)) },

  // ---------- filter + sort ----------
  compute() {
    const cols = this.visibleCols()
    const q = this.query.trim().toLocaleLowerCase("uk")
    const active = Object.entries(this.filters).filter(([, f]) => f && (f.text || f.value != null || f.min != null || f.max != null))
    let rows = this.rows
    if (this.onlySelected) rows = rows.filter((r) => this.selected.has(r.id))
    if (q) {
      const terms = q.split(/\s+/)
      rows = rows.filter((r) => {
        const hay = cols.map((c) => textOf(r.c?.[c.k])).join(" ").toLocaleLowerCase("uk")
        return terms.every((t) => hay.includes(t))
      })
    }
    for (const [k, f] of active) {
      rows = rows.filter((r) => {
        const cell = r.c?.[k]
        if (f.text) return textOf(cell).toLocaleLowerCase("uk").includes(f.text.toLocaleLowerCase("uk"))
        if (f.value != null) return (cell?.v ?? "—") === f.value
        const n = keyOf(cell)
        if (!isNum(n)) return false
        return (f.min == null || n >= f.min) && (f.max == null || n <= f.max)
      })
    }
    const sort = this.state.sort
    if (sort.length) {
      rows = rows.map((r, i) => [r, i]).sort(([a, ia], [b, ib]) => {
        for (const [k, dir] of sort) {
          const x = keyOf(a.c?.[k]), y = keyOf(b.c?.[k])
          if (x == null && y == null) continue
          if (x == null) return 1
          if (y == null) return -1
          const d = isNum(x) && isNum(y) ? x - y : collator.compare(String(x), String(y))
          if (d) return dir === "desc" ? -d : d
        }
        return ia - ib
      }).map(([r]) => r)
    }
    this.view = rows
    this.activeFilters = active.length
  },

  // ---------- layout ----------
  template() {
    const lead = ["44px"]
    if (this.nested) lead.push("40px")
    const cols = this.visibleCols().map((c) => `${this.state.widths[c.k]}px`)
    return [...lead, ...cols, "minmax(16px, 1fr)"].join(" ")
  },

  innerWidth() {
    return 44 + (this.nested ? 40 : 0) + this.visibleCols().reduce((s, c) => s + this.state.widths[c.k], 0) + 16
  },

  offsets() {
    const off = new Array(this.view.length + 1)
    off[0] = 0
    for (let i = 0; i < this.view.length; i++) {
      const id = this.view[i].id
      const extra = this.expanded.has(id) ? (this.nestH.get(id) ?? 160) : 0
      off[i + 1] = off[i] + this.rowH + extra
    }
    return off
  },

  // ---------- build ----------
  build() {
    this.ui.replaceChildren()
    this.ui.classList.add("dg-ready")

    // toolbar
    this.search = h("input", {
      type: "search", class: "dg-search-input", placeholder: "Пошук", "aria-label": `Пошук: ${this.label}`,
      oninput: (e) => { this.query = e.target.value; this.refresh(true) },
      onkeydown: (e) => { if (e.key === "Escape") { e.target.value = ""; this.query = ""; this.refresh(true) } },
    })
    this.filterBtn = h("button", {type: "button", class: "dg-btn", "aria-pressed": "false", onclick: () => this.toggleFilters()},
      svg(ICON.filter), h("span", {text: "Фільтри"}), h("span", {class: "dg-badge", hidden: true}))
    this.colsBtn = h("button", {type: "button", class: "dg-btn", "aria-haspopup": "true", "aria-expanded": "false", onclick: (e) => this.toggleColumnMenu(e)},
      svg(ICON.cols), h("span", {text: "Колонки"}))
    this.expandBtn = this.nested
      ? h("button", {type: "button", class: "dg-btn dg-btn-ghost", onclick: () => this.toggleAll()}, svg(ICON.expand), h("span", {text: "Розгорнути все"}))
      : null
    const exportBtn = h("button", {type: "button", class: "dg-btn dg-btn-ghost", title: "Скачати показані рядки в Excel", onclick: () => this.exportRows(this.view)},
      svg(ICON.excel), h("span", {text: "Excel"}))
    this.count = h("span", {class: "dg-count", "aria-live": "polite"})
    this.toolbar = h("div", {class: "dg-toolbar"},
      h("label", {class: "dg-search"}, svg(ICON.search), this.search, h("kbd", {text: "/", title: "Натисніть / для пошуку"})),
      this.filterBtn, this.colsBtn, this.expandBtn, exportBtn, h("span", {class: "dg-spacer"}), this.count)

    this.chips = h("div", {class: "dg-chips", hidden: true})

    // table
    this.head = h("div", {class: "dg-head", role: "row"})
    this.filterRow = h("div", {class: "dg-filter-row", role: "row", hidden: true})
    this.body = h("div", {class: "dg-body", role: "rowgroup"})
    this.inner = h("div", {class: "dg-inner", role: "grid", "aria-label": this.label, "aria-multiselectable": "true"},
      h("div", {class: "dg-sticky", role: "rowgroup"}, this.head, this.filterRow), this.body)
    this.scroller = h("div", {class: "dg-scroll", tabindex: "-1"}, this.inner)
    this.indicator = h("div", {class: "dg-drop", hidden: true})
    this.scroller.append(this.indicator)
    this.emptyEl = h("div", {class: "dg-empty", hidden: true})

    this.ui.append(this.toolbar, this.chips, this.scroller, this.emptyEl)

    this.scroller.addEventListener("scroll", () => this.paintSoon(), {passive: true})
    this.ro = new ResizeObserver(() => { this.refitIfDefault(); this.paintSoon() })
    this.ro.observe(this.scroller)

    this.body.addEventListener("click", (e) => this.onBodyClick(e))
    this.body.addEventListener("keydown", (e) => {
      if (e.key === " " && e.target.matches(".dg-check")) { e.preventDefault(); e.target.click() }
    })

    this.onKey = (e) => {
      const t = e.target instanceof Element ? e.target : document.body
      if (e.key === "/" && !t.closest("input, textarea, select, [contenteditable]") && this.isPrimary()) {
        e.preventDefault()
        this.search.focus()
      }
      if (e.key === "Escape" && this.selected.size && !t.closest("input")) this.clearSelection()
    }
    document.addEventListener("keydown", this.onKey)

    this.bulk = this.buildBulk()
    bulkHost().append(this.bulk)
    this.rebuildHead()
  },

  // the first grid on the page owns the "/" shortcut
  isPrimary() { return document.querySelector(".dg") === this.el },

  rebuildHead() {
    const tpl = this.template()
    this.inner.style.setProperty("--dg-cols", tpl)
    this.inner.style.width = `max(100%, ${this.innerWidth()}px)`
    this.head.replaceChildren()

    this.selectAll = h("input", {type: "checkbox", class: "dg-check", "aria-label": "Вибрати всі показані рядки",
      onclick: (e) => { e.stopPropagation(); this.toggleAllSelected() }})
    this.head.append(h("div", {class: "dg-hcell dg-lead", role: "columnheader"}, this.selectAll))
    if (this.nested) this.head.append(h("div", {class: "dg-hcell dg-lead", role: "columnheader", "aria-label": "Деталі"}))

    const sort = this.state.sort
    for (const c of this.visibleCols()) {
      const si = sort.findIndex(([k]) => k === c.k)
      const dir = si >= 0 ? sort[si][1] : null
      const arrow = h("span", {class: "dg-sort", "data-dir": dir || "none"}, svg(ICON.up, "dg-ico dg-sort-ico"),
        sort.length > 1 && si >= 0 ? h("span", {class: "dg-sort-n", text: String(si + 1)}) : null)
      const cell = h("div", {
        class: `dg-hcell ${c.a === "r" ? "is-right" : ""}`,
        role: "columnheader",
        tabindex: "0",
        "data-k": c.k,
        "aria-sort": dir ? (dir === "asc" ? "ascending" : "descending") : "none",
        title: c.tip ? `${c.tip}\nКлік — сортувати, Shift+клік — додати до сортування, перетягніть — змінити порядок` : "Клік — сортувати, Shift+клік — додати до сортування, перетягніть — змінити порядок",
      },
      svg(ICON.grip, "dg-ico dg-grip"),
      h("span", {class: "dg-hlabel", text: c.l}),
      arrow,
      h("span", {class: "dg-resize", role: "separator", tabindex: "0", "aria-orientation": "vertical", "aria-label": `Ширина колонки ${c.l}`, "data-k": c.k}))
      cell.addEventListener("pointerdown", (e) => this.onHeadDown(e, c.k))
      cell.addEventListener("keydown", (e) => this.onHeadKey(e, c.k))
      this.head.append(cell)
    }
    this.head.append(h("div", {class: "dg-hcell dg-fill", role: "presentation"}))
    this.buildFilterRow()
    this.rowEls.forEach((el) => el.remove())
    this.nestEls.forEach((el) => el.remove())
    this.rowEls.clear()
    this.nestEls.clear()
  },

  buildFilterRow() {
    this.filterRow.replaceChildren(h("div", {class: "dg-fcell"}))
    if (this.nested) this.filterRow.append(h("div", {class: "dg-fcell"}))
    for (const c of this.visibleCols()) {
      const f = this.filters[c.k] || {}
      let ctl
      if (c.f === "select") {
        const values = [...new Set(this.rows.map((r) => r.c?.[c.k]?.v ?? "—"))].sort(collator.compare).slice(0, 80)
        ctl = h("select", {class: "dg-finput", "aria-label": `Фільтр: ${c.l}`,
          onchange: (e) => { this.setFilter(c.k, e.target.value === "" ? null : {value: e.target.value}) }},
          h("option", {value: "", text: "усі"}), values.map((v) => h("option", {value: v, text: v, selected: f.value === v})))
      } else if (c.f === "range") {
        const num = (ph, key) => h("input", {type: "number", inputmode: "decimal", class: "dg-finput", placeholder: ph, value: f[key] ?? "",
          "aria-label": `${c.l}: ${ph}`, oninput: (e) => {
            const cur = {...(this.filters[c.k] || {})}
            const v = e.target.value === "" ? null : Number(e.target.value)
            cur[key] = Number.isFinite(v) ? v : null
            this.setFilter(c.k, cur.min == null && cur.max == null ? null : cur)
          }})
        ctl = h("div", {class: "dg-range"}, num("від", "min"), num("до", "max"))
      } else {
        ctl = h("input", {type: "text", class: "dg-finput", placeholder: "містить…", value: f.text || "", "aria-label": `Фільтр: ${c.l}`,
          oninput: (e) => this.setFilter(c.k, e.target.value ? {text: e.target.value} : null)})
      }
      this.filterRow.append(h("div", {class: "dg-fcell"}, ctl))
    }
    this.filterRow.append(h("div", {class: "dg-fcell"}))
  },

  setFilter(k, f) {
    if (f) this.filters[k] = f
    else delete this.filters[k]
    this.refresh(true)
  },

  toggleFilters() {
    this.filtersOpen = !this.filtersOpen
    this.filterRow.hidden = !this.filtersOpen
    this.filterBtn.setAttribute("aria-pressed", String(this.filtersOpen))
    if (this.filtersOpen) this.filterRow.querySelector("input, select")?.focus()
    this.paint()
  },

  // ---------- render ----------
  refresh(resetScroll) {
    this.compute()
    if (resetScroll) this.scroller.scrollTop = 0
    this.paintChrome()
    this.paint()
  },

  paintChrome() {
    const total = this.rows.length, shown = this.view.length
    this.count.textContent = shown === total ? `${total} ${plural(total, "рядок", "рядки", "рядків")}` : `${shown} з ${total}`
    const badge = this.filterBtn.querySelector(".dg-badge")
    badge.hidden = !this.activeFilters
    badge.textContent = String(this.activeFilters)

    // chips: sort + filters, each removable
    const chips = []
    if (this.state.sort.length > 1 || (this.state.sort.length && this.state.custom)) {
      const text = this.state.sort.map(([k, d]) => `${this.col(k)?.l} ${d === "asc" ? "↑" : "↓"}`).join(", ")
      chips.push(h("button", {type: "button", class: "dg-chip", onclick: () => { this.state.sort = []; this.saveState(); this.rebuildHead(); this.refresh() }},
        h("span", {class: "dg-chip-k", text: "Сортування"}), h("span", {text}), svg(ICON.x, "dg-ico dg-chip-x")))
    }
    for (const [k, f] of Object.entries(this.filters)) {
      const c = this.col(k)
      const text = f.text ? `містить «${f.text}»` : f.value != null ? f.value : `${f.min ?? "…"} – ${f.max ?? "…"}`
      chips.push(h("button", {type: "button", class: "dg-chip", onclick: () => { delete this.filters[k]; this.buildFilterRow(); this.refresh(true) }},
        h("span", {class: "dg-chip-k", text: c?.l}), h("span", {text}), svg(ICON.x, "dg-ico dg-chip-x")))
    }
    if (this.onlySelected) {
      chips.push(h("button", {type: "button", class: "dg-chip is-accent", onclick: () => { this.onlySelected = false; this.refresh(true); this.paintBulk() }},
        h("span", {text: "Лише вибрані"}), svg(ICON.x, "dg-ico dg-chip-x")))
    }
    this.chips.replaceChildren(...chips)
    this.chips.hidden = chips.length === 0

    const nothing = this.rows.length === 0
    const filteredOut = !nothing && shown === 0
    this.toolbar.hidden = nothing
    this.scroller.hidden = nothing
    this.emptyEl.hidden = !(nothing || filteredOut)
    if (nothing) {
      this.emptyEl.replaceChildren(h("p", {text: this.empty}))
    } else if (filteredOut) {
      this.emptyEl.replaceChildren(
        h("p", {text: this.query ? `Нічого не знайдено за «${this.query}».` : "Жоден рядок не підходить під фільтри."}),
        h("button", {type: "button", class: "dg-btn", text: "Скинути пошук і фільтри", onclick: () => this.clearAll()}))
    }
    if (this.expandBtn) this.expandBtn.querySelector("span").textContent = this.expanded.size ? "Згорнути все" : "Розгорнути все"
    this.paintSelectAll()
  },

  clearAll() {
    this.query = ""
    this.search.value = ""
    this.filters = {}
    this.onlySelected = false
    this.buildFilterRow()
    this.refresh(true)
    this.paintBulk()
  },

  paintSoon() {
    if (this.raf) return
    this.raf = requestAnimationFrame(() => { this.raf = null; this.paint() })
  },

  paint() {
    if (!this.view) return
    const off = this.offsets()
    this.off = off
    const total = off[off.length - 1]
    this.body.style.height = `${total}px`
    const headH = this.head.offsetHeight + (this.filterRow.hidden ? 0 : this.filterRow.offsetHeight)
    const top = Math.max(0, this.scroller.scrollTop - headH)
    const bottom = top + (this.scroller.clientHeight || 600)
    let first = bsearch(off, top)
    let last = bsearch(off, bottom)
    first = Math.max(0, first - OVERSCAN)
    last = Math.min(this.view.length - 1, last + OVERSCAN)

    const keep = new Set()
    const now = Date.now()
    for (let i = first; i <= last; i++) {
      const r = this.view[i]
      if (!r) continue
      keep.add(r.id)
      let el = this.rowEls.get(r.id)
      const sig = JSON.stringify(r) + (this.selected.has(r.id) ? "1" : "0") + (this.expanded.has(r.id) ? "e" : "")
      if (!el) {
        el = this.renderRow(r)
        el._sig = sig
        this.rowEls.set(r.id, el)
        this.body.append(el)
      } else if (el._sig !== sig) {
        const fresh = this.renderRow(r)
        fresh._sig = sig
        fresh.style.transform = el.style.transform
        fresh.classList.add("is-placed")
        el.replaceWith(fresh)
        this.rowEls.set(r.id, fresh)
        el = fresh
      }
      el.style.transform = `translateY(${off[i]}px)`
      el.setAttribute("aria-rowindex", String(i + 2))
      el.classList.toggle("is-odd", i % 2 === 1)
      el.classList.toggle("is-fresh", now - (this.fresh.get(r.id) || 0) < 1600)
      if (!el.classList.contains("is-placed")) requestAnimationFrame(() => el.classList.add("is-placed"))

      if (this.expanded.has(r.id)) {
        let nest = this.nestEls.get(r.id)
        if (!nest || nest._sig !== JSON.stringify(r.x)) {
          const fresh = this.renderNest(r)
          fresh._sig = JSON.stringify(r.x)
          if (nest) nest.replaceWith(fresh)
          else this.body.append(fresh)
          nest = fresh
          this.nestEls.set(r.id, nest)
        }
        nest.style.transform = `translateY(${off[i] + this.rowH}px)`
      }
    }
    for (const [id, el] of this.rowEls) if (!keep.has(id)) { el.remove(); this.rowEls.delete(id) }
    for (const [id, el] of this.nestEls) {
      if (!keep.has(id) || !this.expanded.has(id)) { el.remove(); this.nestEls.delete(id) }
    }
  },

  renderRow(r) {
    const selected = this.selected.has(r.id)
    const row = h("div", {
      class: `dg-row${selected ? " is-selected" : ""}${r.tone ? ` tone-${r.tone}` : ""}${r.href ? " is-link" : ""}${this.expanded.has(r.id) ? " is-open" : ""}`,
      role: "row",
      "aria-selected": String(selected),
      "data-row-id": r.id,
      style: {height: `${this.rowH}px`},
    })
    row.append(h("div", {class: "dg-cell dg-lead", role: "gridcell"},
      h("input", {type: "checkbox", class: "dg-check", checked: selected, "aria-label": `Вибрати рядок ${r.id}`, "data-id": r.id})))
    if (this.nested) {
      const has = r.x && r.x.length
      row.append(h("div", {class: "dg-cell dg-lead", role: "gridcell"}, has
        ? h("button", {type: "button", class: "dg-expander", "aria-expanded": String(this.expanded.has(r.id)), "aria-label": "Показати деталі", "data-expand": r.id}, svg(ICON.chevron))
        : null))
    }
    for (const c of this.visibleCols()) {
      row.append(h("div", {class: `dg-cell t-${c.t}${c.a === "r" ? " is-right" : ""}`, role: "gridcell"}, renderCell(r.c?.[c.k], c)))
    }
    row.append(h("div", {class: "dg-cell dg-fill"}))
    return row
  },

  renderNest(r) {
    const nest = h("div", {class: "dg-nest", role: "row", "data-nest-for": r.id},
      h("div", {class: "dg-nest-card", role: "gridcell"}, r.x.map(renderBlock)))
    nest.style.width = `${Math.max(this.scroller.clientWidth, 320)}px`
    requestAnimationFrame(() => {
      nest.classList.add("is-in")
      const hgt = nest.offsetHeight
      if (this.nestH.get(r.id) !== hgt) { this.nestH.set(r.id, hgt); this.paintSoon() }
    })
    if (!this.nestRO) {
      this.nestRO = new ResizeObserver((entries) => {
        for (const e of entries) {
          const id = e.target.dataset.nestFor
          const hgt = e.target.offsetHeight
          if (id && hgt && this.nestH.get(id) !== hgt) { this.nestH.set(id, hgt); this.paintSoon() }
        }
      })
    }
    this.nestRO.observe(nest)
    return nest
  },

  // ---------- interaction ----------
  onBodyClick(e) {
    const check = e.target.closest(".dg-check")
    if (check) {
      e.stopPropagation()
      this.toggleRow(check.dataset.id, e.shiftKey)
      return
    }
    const exp = e.target.closest("[data-expand]")
    if (exp) { this.toggleExpand(exp.dataset.expand); return }
    if (e.target.closest("a, button, input, select, .dg-nest")) return
    const row = e.target.closest(".dg-row")
    if (!row) return
    const r = this.rows.find((x) => x.id === row.dataset.rowId)
    if (r?.x?.length) this.toggleExpand(r.id)
    else if (r?.href) navigate(this.ui, r.href, r.nav)
  },

  toggleExpand(id) {
    if (this.expanded.has(id)) this.expanded.delete(id)
    else this.expanded.add(id)
    this.paintChrome()
    this.paint()
  },

  toggleAll() {
    if (this.expanded.size) this.expanded.clear()
    else for (const r of this.view) if (r.x?.length) this.expanded.add(r.id)
    this.paintChrome()
    this.paint()
  },

  scrollToRow(id) {
    const i = this.view.findIndex((r) => r.id === id)
    if (i < 0) return
    const off = this.offsets()
    this.scroller.scrollTop = off[i]
    this.scroller.scrollIntoView({block: "nearest", behavior: reduceMotion() ? "auto" : "smooth"})
  },

  toggleRow(id, range) {
    if (range && this.anchor != null) {
      const ids = this.view.map((r) => r.id)
      const a = ids.indexOf(this.anchor), b = ids.indexOf(id)
      if (a >= 0 && b >= 0) {
        const on = !this.selected.has(id) || this.selected.has(this.anchor)
        for (const x of ids.slice(Math.min(a, b), Math.max(a, b) + 1)) on ? this.selected.add(x) : this.selected.delete(x)
      }
    } else {
      this.selected.has(id) ? this.selected.delete(id) : this.selected.add(id)
    }
    this.anchor = id
    this.afterSelect()
  },

  toggleAllSelected() {
    const ids = this.view.map((r) => r.id)
    const all = ids.length && ids.every((x) => this.selected.has(x))
    for (const x of ids) all ? this.selected.delete(x) : this.selected.add(x)
    this.afterSelect()
  },

  clearSelection() {
    this.selected.clear()
    this.onlySelected = false
    this.anchor = null
    this.refresh()
    this.paintBulk()
  },

  afterSelect() {
    if (this.onlySelected && !this.selected.size) this.onlySelected = false
    this.paint()
    this.paintChrome()
    this.paintBulk()
  },

  paintSelectAll() {
    if (!this.selectAll) return
    const ids = this.view.map((r) => r.id)
    const n = ids.filter((x) => this.selected.has(x)).length
    this.selectAll.checked = n > 0 && n === ids.length
    this.selectAll.indeterminate = n > 0 && n < ids.length
  },

  // ---------- bulk bar ----------
  buildBulk() {
    this.bulkCount = h("span", {class: "dg-bulk-count"})
    this.onlyBtn = h("button", {type: "button", class: "dg-bulk-btn", "aria-pressed": "false", onclick: () => {
      this.onlySelected = !this.onlySelected
      this.refresh(true)
      this.paintBulk()
    }}, svg(ICON.eye), h("span", {text: "Лише вибрані"}))
    this.bulkMsg = h("span", {class: "dg-bulk-msg", role: "status"})
    return h("div", {class: "dg-bulk", role: "toolbar", "aria-label": `Дії з вибраними: ${this.label}`, hidden: true},
      h("span", {class: "dg-bulk-label"}, this.bulkCount, h("span", {class: "dg-bulk-of", text: this.label})),
      h("span", {class: "dg-bulk-sep"}),
      h("button", {type: "button", class: "dg-bulk-btn is-primary", onclick: () => this.exportRows(this.selectedRows())}, svg(ICON.excel), h("span", {text: "Excel"})),
      h("button", {type: "button", class: "dg-bulk-btn", onclick: () => this.copyRows(this.selectedRows())}, svg(ICON.copy), h("span", {text: "Копіювати"})),
      this.onlyBtn,
      this.bulkMsg,
      h("button", {type: "button", class: "dg-bulk-btn dg-bulk-close", "aria-label": "Зняти вибір", title: "Зняти вибір (Esc)", onclick: () => this.clearSelection()}, svg(ICON.x)))
  },

  paintBulk() {
    const n = this.selected.size
    this.bulkCount.textContent = `${n} ${plural(n, "вибрано", "вибрано", "вибрано")}`
    this.onlyBtn.setAttribute("aria-pressed", String(this.onlySelected))
    if (n && this.bulk.hidden) {
      this.bulk.hidden = false
      requestAnimationFrame(() => this.bulk.classList.add("is-in"))
    } else if (!n && !this.bulk.hidden) {
      this.bulk.classList.remove("is-in")
      setTimeout(() => { if (!this.selected.size) this.bulk.hidden = true }, reduceMotion() ? 0 : 220)
    }
  },

  selectedRows() {
    const inView = this.view.filter((r) => this.selected.has(r.id))
    const rest = this.rows.filter((r) => this.selected.has(r.id) && !inView.includes(r))
    return [...inView, ...rest]
  },

  flash(text) {
    this.bulkMsg.textContent = text
    clearTimeout(this.flashT)
    this.flashT = setTimeout(() => { this.bulkMsg.textContent = "" }, 2200)
  },

  exportRows(rows) {
    const cols = this.visibleCols()
    const d = new Date(), pad = (n) => String(n).padStart(2, "0")
    const stamp = `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}-${pad(d.getHours())}${pad(d.getMinutes())}`
    downloadXlsx(`${this.file}-${stamp}.xlsx`, this.label, cols.map((c) => ({label: c.l, width: this.state.widths[c.k]})),
      rows.map((r) => cols.map((c) => {
        const cell = r.c?.[c.k]
        if (!cell || cell.v === "—") return null
        if (cell.e != null) return cell.e
        if ((c.t === "num" || c.t === "place") && isNum(cell.s)) return cell.s
        return cell.sub ? `${cell.v} (${cell.sub})` : cell.v
      })))
    if (this.selected.size) this.flash(`Excel: ${rows.length} ${plural(rows.length, "рядок", "рядки", "рядків")}`)
  },

  async copyRows(rows) {
    const cols = this.visibleCols()
    const tsv = [cols.map((c) => c.l), ...rows.map((r) => cols.map((c) => r.c?.[c.k]?.v ?? ""))]
      .map((line) => line.map((v) => String(v).replace(/[\t\n]/g, " ")).join("\t")).join("\n")
    try {
      await navigator.clipboard.writeText(tsv)
      this.flash(`Скопійовано ${rows.length}`)
    } catch {
      this.flash("Буфер обміну недоступний")
    }
  },

  // ---------- column menu ----------
  toggleColumnMenu(e) {
    e.stopPropagation()
    if (this.menu) return this.closeMenu()
    const list = this.state.order.map((k) => {
      const c = this.col(k)
      return h("label", {class: "dg-menu-item"},
        h("input", {type: "checkbox", checked: !this.state.hidden[k], onchange: (ev) => {
          const visible = this.state.order.filter((x) => !this.state.hidden[x])
          if (!ev.target.checked && visible.length <= 1) { ev.target.checked = true; return }
          this.state.hidden[k] = !ev.target.checked
          this.saveState()
          this.rebuildHead()
          this.refresh()
        }}),
        h("span", {text: c.l}))
    })
    this.menu = h("div", {class: "dg-menu", role: "dialog", "aria-label": "Колонки"},
      h("p", {class: "dg-menu-title", text: "Показувати колонки"}),
      h("div", {class: "dg-menu-list"}, list),
      h("div", {class: "dg-menu-foot"},
        h("button", {type: "button", class: "dg-btn dg-btn-ghost", text: "Скинути вигляд", onclick: () => { this.closeMenu(); this.resetState() }})))
    this.colsBtn.after(this.menu)
    this.menu.style.left = `${this.colsBtn.offsetLeft}px`
    this.colsBtn.setAttribute("aria-expanded", "true")
    this.onOutside = (ev) => { if (!this.menu?.contains(ev.target) && ev.target !== this.colsBtn) this.closeMenu() }
    document.addEventListener("pointerdown", this.onOutside)
    this.menu.addEventListener("keydown", (ev) => { if (ev.key === "Escape") { this.closeMenu(); this.colsBtn.focus() } })
    this.menu.querySelector("input")?.focus()
  },

  closeMenu() {
    this.menu?.remove()
    this.menu = null
    this.colsBtn.setAttribute("aria-expanded", "false")
    document.removeEventListener("pointerdown", this.onOutside)
  },

  // ---------- sort ----------
  sortBy(k, multi) {
    let sort = [...this.state.sort]
    const i = sort.findIndex(([x]) => x === k)
    if (multi) {
      if (i < 0) sort.push([k, "asc"])
      else if (sort[i][1] === "asc") sort[i] = [k, "desc"]
      else sort.splice(i, 1)
    } else if (i >= 0 && sort.length === 1) {
      sort = sort[0][1] === "asc" ? [[k, "desc"]] : []
    } else {
      sort = [[k, "asc"]]
    }
    this.state.sort = sort
    this.saveState()
    this.rebuildHead()
    this.refresh()
  },

  onHeadKey(e, k) {
    if (e.target.classList.contains("dg-resize")) {
      if (e.key === "ArrowLeft" || e.key === "ArrowRight") {
        e.preventDefault()
        this.setWidth(k, this.state.widths[k] + (e.key === "ArrowRight" ? 16 : -16))
        this.saveState()
      }
      return
    }
    if (e.key === "Enter" || e.key === " ") { e.preventDefault(); this.sortBy(k, e.shiftKey) }
    if (e.altKey && (e.key === "ArrowLeft" || e.key === "ArrowRight")) {
      e.preventDefault()
      const order = this.state.order.filter((x) => !this.state.hidden[x])
      const i = order.indexOf(k)
      const j = i + (e.key === "ArrowLeft" ? -1 : 1)
      if (j < 0 || j >= order.length) return
      this.moveColumn(k, order[j], e.key === "ArrowRight")
      this.head.querySelector(`[data-k="${CSS.escape(k)}"]`)?.focus()
    }
  },

  setWidth(k, w) {
    this.state.widths[k] = Math.round(Math.min(MAX_W, Math.max(MIN_W, w)))
    this.inner.style.setProperty("--dg-cols", this.template())
    this.inner.style.width = `max(100%, ${this.innerWidth()}px)`
    for (const el of this.nestEls.values()) el.style.width = `${Math.max(this.scroller.clientWidth, 320)}px`
  },

  autoFit(k) {
    const c = this.col(k)
    const ctx = (this.canvas ||= document.createElement("canvas")).getContext("2d")
    const sample = this.head.querySelector(".dg-hlabel")
    const style = getComputedStyle(this.body.querySelector(".dg-cell:not(.dg-lead)") || sample)
    ctx.font = `${style.fontWeight} ${style.fontSize} ${style.fontFamily}`
    let w = ctx.measureText(c.l).width + 64
    for (const r of this.rows.slice(0, 800)) {
      const cell = r.c?.[k]
      if (!cell) continue
      w = Math.max(w, ctx.measureText(cell.v || "").width + (cell.b ? 52 : 36), cell.sub ? ctx.measureText(cell.sub).width * 0.86 + 36 : 0)
    }
    this.setWidth(k, w)
    this.saveState()
  },

  // ---------- drag & drop + resize ----------
  onHeadDown(e, k) {
    if (e.button !== 0) return
    const cell = e.currentTarget
    if (e.target.classList.contains("dg-resize")) return this.startResize(e, k)
    const startX = e.clientX, startY = e.clientY
    let drag = null
    const move = (ev) => {
      if (!drag && Math.hypot(ev.clientX - startX, ev.clientY - startY) > 5) drag = this.startDrag(ev, k, cell)
      if (drag) drag.move(ev)
    }
    const up = (ev) => {
      window.removeEventListener("pointermove", move)
      window.removeEventListener("pointerup", up)
      window.removeEventListener("keydown", esc)
      if (drag) drag.drop(ev)
      else this.sortBy(k, ev.shiftKey)
    }
    const esc = (ev) => { if (ev.key === "Escape" && drag) { drag.cancel(); drag = null; window.removeEventListener("pointermove", move) } }
    window.addEventListener("pointermove", move)
    window.addEventListener("pointerup", up)
    window.addEventListener("keydown", esc)
  },

  startDrag(e, k, cell) {
    const rect = cell.getBoundingClientRect()
    const ghost = h("div", {class: "dg-ghost"}, svg(ICON.grip, "dg-ico dg-grip"), h("span", {text: this.col(k).l}))
    ghost.style.width = `${Math.min(rect.width, 260)}px`
    document.body.append(ghost)
    const dx = Math.min(e.clientX - rect.left, 200)
    cell.classList.add("is-dragging")
    this.inner.classList.add("is-reordering")
    let target = null, after = false, autoScroll = null

    const place = (ev) => {
      ghost.style.transform = `translate(${ev.clientX - dx}px, ${rect.top - 6}px) rotate(-1.5deg)`
      const cells = [...this.head.querySelectorAll(".dg-hcell[data-k]")]
      let best = null
      for (const c of cells) {
        const r = c.getBoundingClientRect()
        if (ev.clientX >= r.left && ev.clientX <= r.right) best = {c, r}
      }
      if (!best) {
        const firstR = cells[0].getBoundingClientRect(), lastR = cells[cells.length - 1].getBoundingClientRect()
        best = ev.clientX < firstR.left ? {c: cells[0], r: firstR} : {c: cells[cells.length - 1], r: lastR}
      }
      target = best.c.dataset.k
      after = ev.clientX > best.r.left + best.r.width / 2
      const sr = this.scroller.getBoundingClientRect()
      const x = (after ? best.r.right : best.r.left) - sr.left + this.scroller.scrollLeft
      this.indicator.hidden = target === k
      this.indicator.style.transform = `translateX(${x - 1}px)`
      this.indicator.style.height = `${Math.min(this.scroller.scrollHeight, this.scroller.clientHeight)}px`
      this.indicator.style.top = `${this.scroller.scrollTop}px`
      clearInterval(autoScroll)
      if (ev.clientX > sr.right - 40) autoScroll = setInterval(() => { this.scroller.scrollLeft += 14 }, 16)
      else if (ev.clientX < sr.left + 40) autoScroll = setInterval(() => { this.scroller.scrollLeft -= 14 }, 16)
    }
    place(e)
    const end = () => {
      clearInterval(autoScroll)
      ghost.remove()
      cell.classList.remove("is-dragging")
      this.inner.classList.remove("is-reordering")
      this.indicator.hidden = true
    }
    return {
      move: place,
      cancel: end,
      drop: () => {
        end()
        if (target && target !== k) this.moveColumn(k, target, after)
      },
    }
  },

  moveColumn(k, target, after) {
    const before = new Map([...this.head.querySelectorAll(".dg-hcell[data-k]")].map((c) => [c.dataset.k, c.getBoundingClientRect().left]))
    const order = this.state.order.filter((x) => x !== k)
    order.splice(order.indexOf(target) + (after ? 1 : 0), 0, k)
    this.state.order = order
    this.saveState()
    this.rebuildHead()
    this.paint()
    if (reduceMotion()) return
    // FLIP: headers glide to their new places
    for (const c of this.head.querySelectorAll(".dg-hcell[data-k]")) {
      const was = before.get(c.dataset.k)
      if (was == null) continue
      const delta = was - c.getBoundingClientRect().left
      if (!delta) continue
      c.animate([{transform: `translateX(${delta}px)`}, {transform: "translateX(0)"}], {duration: 240, easing: "cubic-bezier(.2,.8,.2,1)"})
    }
    this.head.querySelector(`[data-k="${CSS.escape(k)}"]`)?.animate(
      [{backgroundColor: "var(--dg-accent-soft)"}, {backgroundColor: "transparent"}], {duration: 700})
  },

  startResize(e, k) {
    e.preventDefault()
    e.stopPropagation()
    const handle = e.target
    const startX = e.clientX, startW = this.state.widths[k]
    handle.setPointerCapture(e.pointerId)
    handle.classList.add("is-active")
    document.documentElement.classList.add("is-col-resizing")
    const move = (ev) => this.setWidth(k, startW + ev.clientX - startX)
    const up = (ev) => {
      handle.releasePointerCapture(ev.pointerId)
      handle.removeEventListener("pointermove", move)
      handle.removeEventListener("pointerup", up)
      handle.classList.remove("is-active")
      document.documentElement.classList.remove("is-col-resizing")
      this.saveState()
    }
    handle.addEventListener("pointermove", move)
    handle.addEventListener("pointerup", up)
    handle.ondblclick = () => this.autoFit(k)
  },

  scheduleFreshCleanup() {
    clearTimeout(this.freshT)
    this.freshT = setTimeout(() => {
      const now = Date.now()
      for (const [id, t] of this.fresh) if (now - t >= 1600) this.fresh.delete(id)
      this.paint()
    }, 1700)
  },
}

// ---------- cells ----------
function renderCell(cell, col) {
  if (!cell) return h("span", {class: "dg-blank", text: "—"})
  if (cell.v === "—" && !cell.h) return h("span", {class: "dg-blank", text: "—", title: cell.tt})
  let main
  if (cell.b) {
    main = h("span", {class: "pill", "data-tone": cell.b, title: cell.tt}, h("span", {class: "pill-dot", "aria-hidden": "true"}), cell.v)
  } else if (col.t === "place") {
    const n = Number(cell.s ?? cell.v)
    main = h("span", {class: `place${n >= 1 && n <= 3 ? ` place-${n}` : ""}`, text: cell.v, title: cell.tt})
  } else if (col.t === "time") {
    main = timeNode(cell)
  } else if (col.t === "ring") {
    main = h("span", {class: "ring", text: cell.v, title: cell.tt})
  } else {
    main = h("span", {class: col.t === "mono" ? "mono" : "dg-text", text: cell.v, title: cell.tt})
  }
  if (cell.h) {
    const a = link(cell.h, cell.nav, col.t === "ring" ? "dg-link is-ring" : "dg-link")
    a.append(main)
    if (cell.tt) a.title = cell.tt
    main = a
  }
  if (cell.sub == null && cell.bar == null) return main
  const wrap = h("div", {class: "dg-stack"}, main)
  if (cell.sub != null) wrap.append(h("span", {class: "dg-sub", text: cell.sub, title: cell.sub}))
  if (cell.bar != null) {
    const bar = h("span", {class: "speedbar", "aria-hidden": "true"}, h("span", {class: "speedbar-fill"}))
    bar.firstChild.style.width = `${Math.max(2, Math.min(100, cell.bar * 100))}%`
    wrap.append(bar)
  }
  return wrap
}

function timeNode(cell) {
  const v = cell.v || ""
  const approx = v.startsWith("≈ ")
  const text = approx ? v.slice(2) : v
  const sp = text.lastIndexOf(" ")
  const node = h("span", {class: "when", title: cell.tt})
  if (approx) node.append(h("span", {class: "when-approx", text: "≈", title: "Час виправлено за звіркою годинника"}))
  if (sp > 0) node.append(h("span", {class: "when-date", text: text.slice(0, sp)}), h("span", {class: "when-time", text: text.slice(sp + 1)}))
  else node.append(h("span", {class: "when-time", text}))
  return node
}

function link(href, nav, cls) {
  return h("a", {href, class: cls, "data-phx-link": nav === "patch" ? "patch" : "redirect", "data-phx-link-state": "push"})
}

function navigate(container, href, nav) {
  const a = link(href, nav, "")
  a.hidden = true
  container.append(a)
  a.click()
  a.remove()
}

// ---------- nested blocks ----------
function renderBlock(b) {
  switch (b.kind) {
    case "kv":
      return h("dl", {class: "nest-kv"}, b.items.map((it) => [h("dt", {text: it.l}), h("dd", {}, renderCell(it.c, {t: it.t || "text"}))]))
    case "table": {
      const cols = b.cols
      return h("div", {class: "nest-table-wrap"},
        b.title ? h("p", {class: "nest-title", text: b.title}) : null,
        h("table", {class: "nest-table"},
          h("thead", {}, h("tr", {}, cols.map((c) => h("th", {scope: "col", class: c.a === "r" ? "is-right" : null, text: c.l})))),
          h("tbody", {}, b.rows.map((r) => h("tr", {class: r.em ? "is-em" : null, id: r.id},
            cols.map((c) => h("td", {class: c.a === "r" ? "is-right" : null}, renderCell(r.c?.[c.k], {t: c.t || (c.k === "true" ? "time" : "text")}))))))))
    }
    case "formula":
      return h("p", {class: "nest-formula", id: b.id},
        h("span", {text: `${b.v} `}), h("strong", {text: b.strong}), b.sub ? h("span", {class: "nest-muted", text: ` (${b.sub})`}) : null)
    case "list":
      return h("div", {class: "nest-list-wrap"},
        b.title ? h("p", {class: "nest-title", text: b.title}) : null,
        h("ul", {class: "nest-list"}, b.items.map((t) => h("li", {text: t}))))
    case "code":
      return h("div", {class: "nest-code-wrap"},
        b.title ? h("p", {class: `nest-title${b.b ? ` tone-${b.b}` : ""}`, text: b.title}) : null,
        h("pre", {class: `nest-code${b.b ? ` tone-${b.b}` : ""}`, text: b.v}))
    default:
      return h("p", {class: "nest-note"},
        b.badge ? h("span", {class: "pill", "data-tone": b.b || "mute"}, h("span", {class: "pill-dot", "aria-hidden": "true"}), b.badge) : null,
        h("span", {text: b.v}))
  }
}

function bsearch(off, y) {
  let lo = 0, hi = off.length - 2
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1
    if (off[mid] <= y) lo = mid
    else hi = mid - 1
  }
  return Math.max(0, lo)
}

function plural(n, one, few, many) {
  const m10 = n % 10, m100 = n % 100
  if (m10 === 1 && m100 !== 11) return one
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few
  return many
}
