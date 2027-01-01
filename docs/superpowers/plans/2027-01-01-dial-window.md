# The main window as a tuning dial: implementation plan

**Goal:** build [the approved design](../specs/2027-01-01-dial-window-design.md). Carried out in one session, step
by step, with the tests of each step green before the next. Nothing is committed before the owner tried a build.

**Constraints:** both languages for every text; no slogans; notch and menu-bar panel unchanged; `settings.json`
and exported rules unchanged; no new network address; nothing moves while nothing changes.

- [x] **1. Icons and covers.** `src-tauri/src/covers.rs`: `Covers::load(dir)`, `get(music) -> Option<data URI>`,
  `put(music, data URI)`, `observe(&Snapshot)` (only when `keep.kept`), `prune(&[Rule])`. Files named by
  SHA-256, at most 256 KB. `applications::icons(ids) -> HashMap<id, data URI>`, macOS through `mo_app_icon`.
  Commands `application_icons`, `rule_covers`, `keep_cover`, `open_source`. Tests: a foreign or oversized image
  is refused; a cover survives reloading and goes with its rule; another song never becomes a rule's cover.
- [x] **2. Frame.** Transparent title bar on macOS, top bar with four pages and the switch, new colours and type.
- [x] **3. Dial.** `src/dialMath.ts`: `stations(rules)`, `layout(count, focus)`, `ringValue(x, y)`; `src/ruleText.ts`:
  the sentence; `src/usePlayback.ts` taken out of `MediaControls`; `src/Dial.tsx`. Unit tests for 0, 1, 9, 10 and
  100 stations and for the ring's ends; interface tests for every state in the design.
- [x] **4. Rules, History, Settings.** Sentences, "Why did it not play?", sections by index. No setting lost:
  the tests that reach each setting stay and only learn the way to it.
- [x] **5. Editor, introduction, icon.** Same controls; `assets/icon.svg` and the generated icons.
- [ ] **6. Checks.** All suites, both languages at 1100 × 780, 760 × 600 and 390 wide, reduced motion, idle
  processor use in the real application, documents, notarized or local build for the owner.
