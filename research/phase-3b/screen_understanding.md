# Screen understanding and hitting the right target

Research date: 2026-12-27. Builds on `research/notes/04, 05, 07, 08`; those findings are only pointed to, not repeated.

Labels: **[V]** vendor or author measuring their own product or method. **[I]** measured by someone other than the model's maker. **[A]** anecdotal, one developer's machine. **[code]** read in this repository at commit b24482f. **[calc]** my arithmetic. Nothing was run: no model call and no Mac test was made for these notes. "Points" (pt) are macOS points, "px" are image pixels.

**The answer in five lines**
1. The main cause is probably what we send, not the cheap model. Every model gets the whole display squeezed to 1.15 megapixels, and an outline that leaves out positions, structure and the only words that describe unlabelled buttons.
2. Claude Haiku 5.5 is a strong clicker (84.3% on ScreenSpot-Pro [I]), and so is GPT-6 Luna (82% on a 100-item subset [I]). DeepSeek V4.1 Flash is not (26.6%), but cropping lifts it to 72.9% [I]. That DeepSeek number is from an older checkpoint than 1214.
3. Do not add a separate grounding model now. Fix image size, crop to the window, add zoom, and improve the outline first.
4. "Something changed" is not "the right thing happened". Our witness marks a wrong click as `verified`; our own bake-off shows it.
5. Our gate tests one web page in Chromium on Linux (97-99% pass), so it cannot see the user's complaint. A set of real Mac screens is needed before tuning anything.

## What does Open Dive send today, and where can it go wrong?

### Takeaway
Reading the code gives eight concrete defects that match the user's report. Most are small changes. They are a diagnosis from code and from published ablations, not a measured cause: we have no recorded failing sessions from the user's Mac.

### Cited Findings
All from this repository [code].

| # | What happens | Where | Why it hurts |
|---|---|---|---|
| 1 | Every model gets at most 1,568 px on the long edge and 1.15 MP. `imageLimits` is never set to anything else for any model | `Sources/OpenDiveCore/Contracts.swift:50,177`, used in `TaskRunner.swift:250` | That is the limit of *older* Claude models; current ones take 2,576 px and 4,784 tokens (sources below) |
| 2 | The picture is always the whole display, also when the task is in one small window | `Perception.swift:307` (`area: display.frame`) | Most pixels go to desktop and other windows |
| 3 | Anthropic's `zoom` is switched off, and no other model has a zoom tool. The comment covers `screenshot` as redundant; that reason does not hold for zoom | `Sources/OpenDiveModels/AnthropicFormat.swift:10` | A model that cannot read something has no way to look closer |
| 4 | `hints` (help text, developer identifier) are read but "Not shown to the model" | `Snapshot.swift` (doc comment of `hints`), `AXTree.swift:466,497` | An icon button with help "Compose" and no title reaches the model as `e12 Button ""` |
| 5 | The outline gives no position, no size and no nesting, although `frame` and `parent` are known | `Snapshot.outline()` | The model cannot match `e12` with what it sees in the picture, nor tell which panel, row or dialog it belongs to |
| 6 | Every text is cut at 120 characters, and the list at 400 elements in reading order. The menu bar is the last root, so it is cut first. The model is told "N more elements not listed" but has no tool to get them | `Snapshot.outline(maxElements: 400, maxTextLength: 120)`, `Perception.look` (order of `roots`) | Paragraphs, mails and long cells cannot be read from the list; in a big window menus vanish |
| 7 | A group without a name is never listed, also when it can be pressed. Actions are asked only at click time | `AXTree.swift` (`structural`, `isNamed`); `MacDesktop.swift:226` | Web and Electron buttons made of plain boxes exist only in the shrunk picture |
| 8 | For a click, "verified" means *any* difference between two readings, or in the pixels near the target. The model is told only "Done." | `Runner/Witness.swift` (`hasEffect`, default case), `Prompt.result` | A click on the wrong button is confirmed as success |

Already good, keep: hidden and covered elements are dropped, "more above/below" marks, stable numbers across screens, `Proof` against stale targets, waking Chromium's tree once with back-off.

**Image size on real Macs [calc]** (`fittedImageSize` applied to a 2x display; Claude patch = 28 px)

| Display or window | Today | px per point | A 16 pt icon | 13 pt text | Claude's current limit |
|---|---|---|---|---|---|
| 14" laptop, 1512x982 pt | 1330x864 | 0.88 | 14 px, half a patch | 11 px | 2377x1544, icon 25 px |
| 16" laptop, 1728x1117 pt | 1333x862 | 0.77 | 12 px | 10 px | 2380x1538, icon 22 px |
| 27" 5K, 2560x1440 pt | 1429x804 | 0.56 | 9 px, a third of a patch | 7 px | 2576x1449, icon 16 px |
| Window 1000x700 pt, cropped | (not cropped today) | 1.28 if cropped at today's limit | 20 px | 17 px | 2000x1400, native, icon 32 px |

**Own bake-off of 2026-12-24** (40 tasks x 3, a fixture page in Chromium on a Linux sandbox): Haiku 5.5 99.2%, Muse Ember 1.1 99.2%, GPT-6 Luna 96.7%, DeepSeek V4.1 Flash 1214 96.7% — `eval/results/bakeoff-7dfc695-gate-*.md`. The failures point the same way:
- `records-print`: "the printer-symbol button", an icon without a name. DeepSeek and GPT-6 Luna each clicked its neighbour by coordinates (y=94; x=203 and 204). The page said "Refreshed.", and the step was logged **`verified`**.
- `orders-largest`: GPT-6 Luna took the highest *visible* total in 3 of 3 runs; the real highest was further down the list.

**Speed left over:** a reading of 391 nodes takes 24.8 ms median, with picture 90 ms, on a virtual M4 — `eval/results/mac-2026-12-25.md`. A few more attributes per element are affordable.

### Inferences
- Row 4 (hints) is the cheapest repair: the data is already in memory. Hints are untrusted text like labels, so they need `ScreenText.clean`, and must never lower a risk tier.
- The gate passing at 97-99% while the user calls the app bad means that the gate measures the wrong thing, not that the user is wrong.

### Gaps
- No trace from the user's Mac was available. The first step should be to record: screen, outline, picture and model reply of a failing task, with the person's consent.
- Whether real apps the user works in have many unlabelled pressable groups is unknown; count them on the Mac.

## Which input gives the best task success?

### Takeaway
Tree plus screenshot, acting through element ids, is the best default; it helps weak models most and protects all models on crowded screens. Numbered marks on the picture are not worth building. Crops give the largest measured gain for weak clickers. Keep old full screenshots few.

### Cited Findings
**ComponentBench** (Duke and Amazon, COLM 2026): 2,910 short web tasks, same harness, only what the agent sees and how it points changes [I]. "AX-tree" here means tree **plus screenshot**, acting by element — [arXiv 2608.18307](https://arxiv.org/abs/2608.18307)

| Model | Tree + screenshot, by element | Numbered marks | Screenshot only, by pixel |
|---|---|---|---|
| Gemini 3 Flash | **89.6** | 87.1 | 85.4 |
| GPT-5.4 | 81.5 | 77.0 | **83.8** |
| GPT-5.4 mini | **79.1** | 74.7 | 77.1 |
| GPT-5 mini | **83.1** | 78.5 | 48.9 |
| Gemini 3.1 Flash-Lite | **77.7** | 73.5 | 63.3 |
| Qwen3-VL-235B | **77.0** | 54.4 | 50.5 |

- Medium clutter costs pixel agents 14.3 points and tree agents 0.2; tight spacing 13.6 against 4.5. GPT-5.4 is better by pixel on clean pages (86.1 vs 81.6), and worse on cluttered ones (72.6 vs 82.3) — same paper.
- 123 tasks work reliably by tree and fail by pixel; 52 the other way round — same paper.
- Drag and drop and sliders stay hard in every mode (drag and drop 47.7% on average) — same paper.
- What fails, over 8,864 failed traces: setting a continuous value 20.2%, an opened popover or edit mode lost before it was confirmed 19.9%, never pressing Save/OK 11.6%, wrong instance 11.2%, loops 11.2% (a symptom: 55.8% of all failures end in one) — same paper.

**Desktop:** small ablation in a safety paper: Claude Opus 4.5 61.5% with screenshot, 68.0% with tree + screenshot, 56.4% with marks; GPT-5.2 59.0 / 59.0 / 56.4 [I] — [ProjGuard, appendix B.1](https://arxiv.org/abs/2605.13631)

**macOS**
- Adding a harness of accessibility first, then OCR, then vision, to Codex: 41.1% to 50.0% on macOSWorld tasks. Apps with a good tree 45.2 to 55.3; with a poor one 27.8 to 33.3 [V] — [Tactile](https://arxiv.org/html/2607.14443v1). No separate numbers for its three layers.
- Tree instead of screenshots, whole forms in one call, start tree attached before the first model call, stable ids: 11/21 to 21/21 passes, median task 35.6 to 9.7 s, model calls 10 to 4, with Claude Opus 5.5 [V, 7 tasks x 3] — [pi-cua-integration PR 64](https://github.com/code-yeongyu/pi-cua-integration/pull/64)
- The same models do 3 to 10 points worse on macOS than on Ubuntu for the same tasks [I, older models] — [MacArena](https://arxiv.org/html/2606.06560v1)
- Cua Driver Bench compares drivers with one model (Claude Sonnet 5.5), not inputs: 78% / 70% / 64% / 53% in the foreground on macOS for cua-driver, agent-desktop, browser-use and Codex Computer Use (the first three run by Scale, the last by Cua itself; published by the maker of cua-driver) — [Cua](https://cua.ai/blog/cua-driver-bench)

**More than one frame**
- Putting *full* screenshots of past runs in the prompt cut "misread the state" errors from 73.1 to 69.6% of failures, but raised "did not find a hidden menu or operation" from 67.1 to 78.8%, and grounding errors from 27.5 to 36.1%. *Crops around the place of action* gave the best result: 18.3 to 27.2% success (GPT-5.4 mini, OSWorld) [V method] — [Naive Visual Memory is Not Enough](https://arxiv.org/abs/2606.14106). This is about memory of other runs, not about the last frame of this one.
- Anthropic keeps the 3 newest screenshots and prunes older ones in blocks of 25 [V, 4.6/4.7 models] — [best practices](https://claude.com/blog/best-practices-for-computer-and-browser-use-with-claude). Note 04 warns that pruning can be refused on the 5.6 models.

### Inferences
- Our choice "tree first, ids before coordinates" is right. The problem is the quality of both parts, not the order.
- Marks lose to tree + screenshot for all six models above. Instead of drawing numbers, put each element's position *in image pixels* into the outline. That joins the two views without covering the picture.
- What changed since the last screen should be told as text (appeared, gone, new value). No ablation of such diffs for desktop agents was found; the macOS PR above uses them together with other changes.

### Gaps
- No published ablation on macOS isolates tree / screenshot / both / crops / OCR. We must run it ourselves.
- No ablation at all for the current small models (Haiku 5.5, GPT-6 Luna, DeepSeek 1214) with tree + picture.
- An older blog figure (tree + screenshot 69-72% vs 56% for marks on OSWorld) could not be traced to a primary source and is not used.

## Which grounding methods are usable today, and when does a separate grounding model help?

### Takeaway
For Haiku 5.5 and GPT-6 Luna a separate grounder is a step *back*: both beat every local model in note 05. DeepSeek V4.1 Flash gains a lot, but from cropping with the same model, not from another one. Keep Holo-3.1-4B only for a later local mode.

### Cited Findings
**Click accuracy of the models we offer**

| Model | ScreenSpot-Pro, one direct click | With crop-and-verify loop | Source |
|---|---|---|---|
| Claude Haiku 5.5 | **84.3** (full set, 1,581) | not measured | [ClickWise, table S12](https://arxiv.org/abs/2612.11116) [I] |
| GPT-6 Luna, medium effort | **82** (100 items) | 80 | [GUI-Lens, table 8](https://arxiv.org/abs/2608.03270) [I] |
| GPT-6.1 Sol, medium | 96 (100 items) | 95 | same [I] |
| GPT-5.5 | 74.8 | 87.9 | same, table 1 [I for the direct click, V for the method] |
| Claude Opus 4.7 | 57.4 | 82.3 | same |
| **DeepSeek V4.1 Flash** | **26.6** | **72.9** | same |
| Gemma 4 31B | 7.5 | 69.5 | same |
| Holo-3.1-4B, local | 50-51 | - | note 05 |

- **Caution on DeepSeek:** the paper's last version is of 2026-10-30, so it cannot have used checkpoint 1214 of 2026-12-14, which was trained for computer use. On OSWorld-G (ordinary desktop screens) the older one had 54.7 direct and 82.7 with crops — [GUI-Lens, table 3](https://arxiv.org/abs/2608.03270).
- Images were sent at each service's own limit: 30.7 MP for the GPT-6 models, 1.81 MP for DeepSeek, Haiku resized to its API limit — same papers. We send 1.15 MP, so **our users do not get these numbers today**.
- **Size decides.** Over eight models, a target under half a vision patch is hit in 7% of cases, one of at least one patch in about 60%. A miss of GPT-6.1 Sol on a 23x23 px icon became a hit when the picture was enlarged 1.5x — [GUI-Lens, figure 5](https://arxiv.org/abs/2608.03270)
- What the parts are worth, ablation on 300 items — same paper, table 5:

| Left out | GPT-5.5 (88.7) | DeepSeek V4.1 Flash (71.7) |
|---|---|---|
| Cropping | -10.4 | **-61.7** |
| OCR text and detected elements with coordinates in the prompt | -1.0 (not significant) | **-14.0** |
| Checking the marked click | -1.7 (not significant) | -6.0 |

- Simple zoom around the model's own first guess: DeepSeek 26.6 to 58.6 (ZoomClick) — same paper, table 1. On ordinary OSWorld-G screens that simple method did *not* help it (54.7 to 50.6), the full loop did (82.7) — table 3.
- Time, GPT-5.5: 33.3 s for one direct click, 42.1 s for two crops without check (77.3 to 87.7%), 118 s for the full loop (90.3%) — same paper, figure 6. Absolute times are far too slow for us; the ratio 1.27x is what counts.
- **Coordinate format** changes results by up to 79 points (100 items): GPT-6 Luna 82 in pixels, 78 in 0-1000, but **3 through a tool call with a coordinate argument**. DeepSeek V4.1: 0 in pixels, 18 in 0-1000, 22 through a tool call. The authors pad DeepSeek's pictures to at most 16:9, "since it otherwise mixes pixel and relative coordinates on very wide or small images" — same paper, table 9 and appendix A.
- **Knowing when not to click.** ClickWise, 3,473 cases from 97 apps. Haiku 5.5: right click 97.8%, refuses a missing target in 89.2%, but one *blocked by a dialog* in only 12.9%, and a disabled one in 50.9%. Naming the conditions "visible, reachable, enabled" in the prompt lifts blocked to 62.7%; thinking first lifts it to 99.1%. GPT-6.1 Sol refuses blocked targets in 99.3% — [ClickWise, tables 2 and S7](https://arxiv.org/abs/2612.11116) [I]
- Local models and licences: note 05 (Holo-3.1-4B, Apache-2.0, 50% on ScreenSpot-Pro). New from the same board: more pixels help local models too, Lumi-VL-8B 55.7% at 2 MP and 64.8% at 4 MP, at 1.8x the time — [OpenSkydive benchmarks](https://openskydive.ai/benchmarks/) [S]

### Inferences
- **When does a separate grounder help?** Only if the planner's own direct click is weak *and* cropping with the planner itself is too slow or not possible. Of our defaults that is at most DeepSeek, and there cropping comes first.
- The catalogue sets DeepSeek to `points: .imagePixels`, which skips calibration (`Catalogue.swift`). The paper's 0% for pixels is a warning, not proof: other checkpoint, other prompt, plain text answer. Test on real screenshots, not on the large coloured squares of `Calibration.swift`.
- GPT-6 Luna's 3% through a tool call matters if Luna is ever used through a gateway with our own `click_at` tool. Our gate used `openrouter:openai/gpt-6-luna` that way, and the unnamed icon missed there. OpenAI's own `computer` tool was not tested in the paper.
- Because we have the tree, "blocked" and "disabled" can be decided by code (a sheet is open, `isEnabled`, hit test). That is free, and more reliable than asking a model.

### Gaps
- DeepSeek 1214 direct-click accuracy; Haiku 5.5 with thinking off at 1.15 MP against its full limit; any of these models on macOS screenshots only. All cheap to measure (see the last section).
- No independent grounding number was found for GPT-6.1 Terra, GPT-6.2 Sol, Gemini Helium, Gemini 3.5 Flash-Lite, Muse Ember 1.1, Haiku through a gateway, or Opus/Sonnet 5.6.

## Which current models are best at computer use, and is the cheap default the cause of the errors?

### Takeaway
For short tasks the cheap default is probably not the main cause: Haiku 5.5 clicks as well as far dearer models and passes our gate. It is a cause in long tasks, where low effort costs a lot. DeepSeek V4.1 Flash, used in the user's voice test, is the weakest pointer of our three cheap ones.

### Cited Findings
**Independent results that are new since note 04** (speed, price and vendor scores stand there)

| Test | Result | Source |
|---|---|---|
| CUA-bench Work, long tasks, 2026-12-02 | Claude Opus 5.5 43.6 (±8) at $36.46 per test; Gemini 4 Carbon 30.0 at $72.27; Gemini 4 Neon 27.5; GPT-6.2 Sol 25.0 at **$3.58**; Kimi K3.1 Pro 17.5; **DeepSeek V4.1 Flash 1017 5.0** at $5.84 | [Vals AI](https://www.vals.ai/content/best-computer-use-agents) [I] |
| CUA-bench Game, screenshots, 2026-10-13 | GPT-6 Astra 19.2, Claude Opus 5.5 14.0, Fable 5.1 13.2; 15 to 70 s per action | same [I] |
| Clicking | Haiku 5.5 97.8, Opus 5.5 98.8, GPT-6.1 Sol 99.1 on usable targets | [ClickWise](https://arxiv.org/abs/2612.11116) [I] |

- Vals lists neither Haiku 5.5 nor GPT-6 Luna, and tested the 1017 checkpoint of DeepSeek, not 1214 — [Vals AI](https://www.vals.ai/content/best-computer-use-agents)
- Our own gate: Haiku 99.2% at $0.17 and 1.84 s per step; Luna 96.7% at $0.08 and 1.42 s; DeepSeek 96.7% at $0.11 and 1.41 s (120 runs each; the intervals overlap) — `eval/results/`
- We run Haiku, Luna and DeepSeek with effort `none` — `Sources/OpenDiveModels/Catalogue.swift` [code]. On long tasks low effort is costly (note 04: Opus 5 18.8% at low against 44.3% at max).

**What vendors recommend**

| | Size | Coordinates | Small targets |
|---|---|---|---|
| Anthropic, current models | At most 2,576 px and 4,784 tokens (`ceil(w/28)*ceil(h/28)`). For desktop tasks 1024x768 or 1280x720; avoid *display* resolutions above 1920x1080. Larger tool images are **rejected** | Absolute pixels of the picture sent. "Does not work well" with 0-1000 | Keep `zoom` on; "crop the region of interest and send the crop" |
| OpenAI | `detail: "original"`; map back if you shrink | Pixels | Page says nothing on cropping |
| Google | 1,120 tokens per image by default (note 04) | 0-999 | - |
| DeepSeek | 1,024 tokens, about 1.8 MP; the guide is silent on size and coordinates | undocumented | - |

Sources: [Anthropic computer use](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool.md), [Anthropic coordinates](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates), [OpenAI](https://developers.openai.com/api/docs/guides/tools-computer-use), [DeepSeek](https://api-docs.deepseek.com/guides/computer_use), DeepSeek size measured in [GUI-Lens](https://arxiv.org/abs/2608.03270). All [V] unless said.

- Anthropic's `transformations: {"oversized_image": "error"}` on an image block turns silent resizing into an error — [coordinates page](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates)
- Tested by Anthropic without gain: grids over the picture, tiles, the choice of resize algorithm (4.6/4.7 models) — [best practices](https://claude.com/blog/best-practices-for-computer-and-browser-use-with-claude)

### Inferences
- Anthropic's 1280x720 advice is about a virtual display that shows *large* controls at that size. A Retina display shrunk to 1330x864 shows small ones. The advice that fits us is "crop, then zoom".
- Suggested defaults, to be confirmed by the test below: Haiku 5.5 stays; DeepSeek uses points only with the crop step; escalate to Sonnet 5.6 or GPT-6.2 Sol after two failed checks or beyond about 15 steps. **Bias note: these notes were written by a Claude model.** The Haiku figure comes from an independent paper, but the bake-off must decide.
- A Haiku window picture at full limit costs 3,600 tokens or about $0.0005 to write, against 1,488 tokens and $0.0002 today [calc from note 04 prices]. The bigger price is time to upload and read, and reaching the 70,000-token cap earlier. Measure both.

### Gaps
- No independent end-to-end desktop result for Haiku 5.5, GPT-6 Luna, DeepSeek 1214, Opus 5.6 or GPT-6.3 Astra was found.
- Time from picture to action at 1.15 MP against 3.7 MP: not published for any of them.

## What breaks accessibility-based agents on macOS, and what helps?

### Takeaway
A tree is missing, thin or false in a known set of app classes. Decide per window, from the tree itself, whether to add OCR, and use a per-app-class policy. Apple's OCR is good and local, but on macOS 27 it can stall for almost a minute or hang for good, so it must run in a helper process.

### Cited Findings
| Failure | Remedy with source | We |
|---|---|---|
| Chromium/Electron tree is off, or false after writing | `AXManualAccessibility` once, back-off; trust the picture (note 07) | done / partly |
| Buttons without a name | Read the element's own text nodes first, not those of its siblings: native-devtools-mcp had to undo composite names (search excerpt only; it may concern its browser route, not the macOS tree) — [changelog](https://docs.rs/crate/native-devtools-mcp/latest/source/CHANGELOG.md). For us also help and identifier | missing |
| Rows that refuse a press | Set `AXSelectedRows` on the table — [same changelog, v0.9.0](https://docs.rs/crate/native-devtools-mcp/latest/source/CHANGELOG.md) | check |
| Stale ids | Ids carry a generation; old ones are refused — same | done, better |
| Web areas hide what lies in them | Hit test drills deeper with `AXUIElementCopyElementAtPosition` — same, v0.4.4 | used before clicks only |
| Empty tree | OCR only then; words become clickable boxes, at most 300, confidence above 0.3 — [deskhand PR 57](https://github.com/all3n2601/deskhand/pull/57) | missing |
| Canvas: timelines, previews | Only vision works — [Tactile](https://arxiv.org/html/2607.14443v1) | picture |
| Huge trees | One read limited to 250 elements, 60 children per container, 3 s — [PR 64](https://github.com/code-yeongyu/pi-cua-integration/pull/64); full state of one Zoom window had 412-468 elements and took 0.24-0.85 s — [Tactile](https://arxiv.org/html/2607.14443v1) | limits exist, no way to ask for the rest |

**Apple's Vision OCR**
- Speed, all [A]: 143-146 ms for 1200x1000 px — [deskhand](https://github.com/all3n2601/deskhand/pull/57); about 0.85 s for a dense 3600x2338 display on an M1 Pro — [Snapzy PR 858](https://github.com/duongductrong/Snapzy/pull/858). So read the window or a region, not the display.
- **Cold start:** after each macOS build the accurate model is compiled per app: about 53-55 s on macOS 27.2.1, and `.fast` in the same process waits too. A warm-up at launch or a helper process solves it — [Snapzy PR 858](https://github.com/duongductrong/Snapzy/pull/858) [A]
- **macOS 27 faults:** the old `VNRecognizeTextRequest` can return nothing without an error; on 27.0.1 and 27.2 `perform` sometimes never returns and `cancel()` does nothing (reported to Apple as FB25403069) — [macshot issue 439](https://github.com/sw33tLie/macshot/issues/439) [A]
- Language correction off is better for interface text — [native-devtools-mcp v0.3.6](https://docs.rs/crate/native-devtools-mcp/latest/source/CHANGELOG.md)

**New from Apple**
- macOS 26: `RecognizeDocumentsRequest` reads the structure of a document in a picture — [WWDC25](https://developer.apple.com/videos/play/wwdc2025/272/)
- macOS 27: Foundation Models takes pictures; `OCRTool` for that model returns **one string of text, without places** — [WWDC26 session 237](https://developer.apple.com/videos/play/wwdc2026/237/), [OCRTool](https://developer.apple.com/documentation/vision/ocrtool.md). For click targets use `RecognizeTextRequest`, which gives boxes.
- Neither page offers a request that finds buttons or icons on a screen.

### Inferences
- Rule for OCR: run it when the front window has fewer than a handful of *named, visible* controls for its size, or when a listed web area or canvas has no children, or when the model asks. List results as `t3 Text "Export" (OCR)` with position, apart from real elements, and with the same distrust.
- "OCR must be interruptible" is our own rule (CLAUDE.md), and `cancel()` does not always work. Hence a small helper process that can be killed, one request at a time, timeout about 1 s, never waited for on the first turn.
- Pressable groups without a name: ask `AXUIElementCopyActionNames` for unnamed groups in web areas whose children are only text or images, then list one element named by its own text. Limit the count; each is a round trip.
- Several displays: picture and tree must come from the display of the front window. We already warn when they differ (`Perception.swift`); a crop to the window removes the case.

### Gaps
- No measurement found of how many Mac apps have poor trees *today*. Screen2AX (2025) exists, but is about building trees from pictures.
- No accuracy test of Vision on 13 pt interface text on macOS 27, and no timing on M4/M5 beyond single reports.
- arc-cua, said in a search excerpt to add OCR only when no labelled control exists (Spotify as example): its page did not load, so not confirmed.

## How should the outline be written?

### Takeaway
Grouped by region, open dialog first, positions as centre points, without repeats. That cut tokens to 22% and *raised* success in the one good ablation. Do not let a small model pick the lines. Offer a search tool instead of hiding things for good.

### Cited Findings
**A11y-Compressor**, 358 OSWorld tasks, Qwen3-VL-32B, by rules only, no extra model [V method, small effect sizes, low absolute scores, best of several tries counted] — [arXiv 2605.00551](https://arxiv.org/abs/2605.00551)

| Input | Success | Tokens |
|---|---|---|
| Screenshot only | 7.0% | - |
| Plain tree, one line per element | 15.6% | 100% |
| Lines chosen by a small model (LineRetriever) | 15.1% | in between |
| **Dialog first + no repeats + regions + centre points** | **20.7%** | about 22% |
| Only one of the three steps | 13.4 / 15.6 / 13.4% | |

- The three steps only help together. Clicking a top-left corner instead of the centre was a source of misses — same paper.
- Web pages: picking lines with a model costs more time than it saves (FocusAgent over 100 s per page in that test); a rule-based filter gave 2.2x faster steps, but kept only 84% of the success — [NEC, arXiv 2605.29397](https://arxiv.org/abs/2605.29397)
- A short list of possible actions instead of tree + screenshot each step: 646k to 118k tokens, 49.7 to 28.1 s, success 23/24 against 24/24 [V, own tasks] — [dev.to article, read through a copy](https://wpnews.pro/news/macos-computer-use-1-8x-faster-85-cheaper-than-cua-driver-alone)
- Anthropic: text instructions before the picture [V] — [best practices](https://claude.com/blog/best-practices-for-computer-and-browser-use-with-claude)

### Inferences
Proposed form (an example of mine, to be tested):

```
app: Mail | window: Inbox (3 unread)
DIALOG "Delete message?"  (blocks everything below)
 e41 Button "Cancel" @612,440 default
 e42 Button "Delete" @700,440
TOOLBAR
 e5 Button "" help:"Compose new message" @88,52
SIDEBAR
 e9 Row "Inbox" selected @70,130
LIST "Messages"  rows 1-14 of 212, more below
 e20 Row "Ana Ruiz | Invoice | 09:14" @320,140
changed since last screen: + DIALOG "Delete message?"; e42 is new
```
- Positions in pixels of the picture sent, so they match what the model sees and says. Only centre points; sizes only for sliders and canvases.
- Order when it must be cut: dialog, focused element and its surroundings, then controls, then the visible content, then the rest of the menus as one line of names. Budget to start with: 3,000 tokens; the paper's version stays at or below about 3,500.
- Text: 120 characters for controls, but whole text (up to 2,000 characters) for the focused field, the selected row and the main text of a page. Add `find(text)` and `read(id)` tools for the rest; both read the tree again and never act.
- Say how much there is ("rows 1-14 of 212"). That targets our `orders-largest` failure.
- Positions change when a page scrolls and would weaken the prompt cache only for the newest screen, which is new anyway.

### Gaps
- No ablation of outline formats for a current small model or for macOS trees. All of the above is to be tested as separate switches.

## How can a wrong click be noticed with few false alarms?

### Takeaway
Three layers: check the target by code before the click, tell the model exactly what was hit and what changed after it, and use a judge model only for the doubtful rest. Judging from pictures alone gives too many false "successes" to be trusted.

### Cited Findings
**Before the click**
- A yes/no question about the marked click, as a second call: refusals of blocked targets by Haiku 12.9 to 94.6% and disabled 50.9 to 91.3%, right clicks 97.8 to 96.7%, refusals of missing targets 89.2 to 84.1%. **On tiny targets it rejects good clicks:** ScreenSpot-Pro 84.3 to 78.6% — [ClickWise, tables S7 and S12](https://arxiv.org/abs/2612.11116) [I]
- The model's own token probabilities find wrong clicks only weakly (AUROC up to 0.735; the riskiest 5% of clicks are wrong in 45-59% of cases), tested on phone screens with open models — [What Makes a Wrong Click?](https://arxiv.org/abs/2612.06972) [V method]

**After the click**
- Telling Haiku "your click had no effect; the screen did not change" makes it give up on a dead target in 44% after one round and 68% after three; open models practically never (7.6 to 8.7%) — [ClickWise](https://arxiv.org/abs/2612.11116) [I]

**At the end of the task**, OSWorld: wrong "success" verdicts — [VeriCUA, table 1](https://arxiv.org/abs/2610.40578) [V method]

| Judge | False success rate | Right verdicts |
|---|---|---|
| Model looks at pictures | 27.9% | 73.4% |
| Generated check script | 25.9% | 75.9% |
| Judge that may look further, and may say "cannot tell" | 13.9% | 79.5%; 88.7% where it decides (78% of cases) |

- For web tasks, a carefully built judge that reads all pictures against a list of criteria falls to 1-8% false successes; simple ones have 22-45% or more — [The Art of Building Verifiers](https://arxiv.org/abs/2604.06240) [V method]

### Inferences
1. **Before:** hit test at the point and compare with the element the model named. If a sheet or dialog covers it, or it is disabled, refuse with the reason. For `click_at` on something that *is* listed, use that element and say so.
2. **After, by code:** replace "Done." by facts: `Clicked Button "Refresh" (e7). Changed: text "Refreshed." appeared.` The model can then see that it was the wrong button. Three outcomes instead of two: *expected effect* (value set, app in front, dialog closed), *something changed*, *nothing changed*. Only the first may be called done. This keeps the CLAUDE.md rule and closes the hole of row 8.
3. Let the model say what it expects, in one optional short argument (`expect: "print dialog"`), and compare by code. The macOS PR above does this (`expect e3 = Ada`) as part of its gain.
4. **Judge model** (OpenAI Decisions with GPT-6 Luna, or the user's own model) only for clicks by coordinate, for elements without a name, and before `finish` when nothing proves the result. It must be allowed to answer "cannot tell". Measure its false alarms first; it may never overrule code.
5. After two misses on the same target, change the method (zoom, menu, keyboard), not the point by a few pixels.

### Gaps
- No study measures false alarms of a check after *each single action* on a desktop. We have to measure our own.
- An article in Towards Data Science with false-alarm numbers for such a check could not be read (HTTP 403; a try through a mirror was blocked by this session's permission check), so it is not used.

## Recommended pipeline and how to measure it

### Takeaway
Build the measurement first, then the cheap repairs in the outline and the picture, then zoom and checking. OCR and a crop step for weak models come next; a local grounder only for a local mode.

### Cited Findings
The evidence is in the sections above. Two more facts shape the measurement:
- The same harness and model with equal scores can still differ in 17% of tasks between runs; use paired tests (note 08).
- MacArena's native tasks are MIT-licensed, and MacAgentBench has 676 rule-checked tasks on macOS 26 (note 08).

### Inferences
**Order by expected gain per effort.** Gains are judgements from other people's models, not promises. Effort: S = small change in one or two files, M = a new part with tests, L = a new subsystem.

| # | Change | Effort | Expected gain | Done when |
|---|---|---|---|---|
| 0 | **DiveSight**, the test below, plus recording of failing tasks with consent | M | none by itself; without it all else is guessing | Baseline of three models in the repository |
| 1 | Show help/identifier for elements without a name, cleaned and marked as such | S | High for icon toolbars | Right target on the unnamed-icon set clearly up |
| 2 | Image limits per model (Claude 2,576 px / 4,784 tokens, GPT-6 original, DeepSeek 1.8 MP and at most 16:9), checked per provider route | S | High on 5K and 16" displays | No resized or rejected picture; time per step measured |
| 3 | Picture = front window with a margin, plus open menus and dialogs of other apps that lie on it; whole display when switching apps, on request, or with several windows in play | M | High for pointing and reading | Covers menus outside the window; masks for private windows proved again |
| 4 | Say what was hit and what changed; three outcomes; block covered and disabled targets by code | M | High against "says done, but is not" | A wrong click on the fixture is never reported as success |
| 5 | Outline: dialog first, regions, centre points in picture pixels, row counts, more text where it is read | M | Medium to high, also fewer tokens | Better or equal on DiveSight at fewer tokens |
| 6 | `zoom(region or id)` for every model, Anthropic's own member switched on; returns native pixels; points stay in full-picture coordinates | M | High for DeepSeek and small text | Small-text questions answered; used in under a fifth of steps |
| 7 | `find(text)` and `read(id)` | S | Medium for long pages and big trees | `orders-largest` passes 3 of 3 with all models |
| 8 | Pressable groups without a name in web areas | M | Medium for Electron | Counted on Slack, VS Code, Notion, Discord, Spotify |
| 9 | Automatic second look for weak pointers: crop around the first guess, same model points again. By measured accuracy of the model, not by name; never for Haiku or Luna by default | M | High for DeepSeek, zero or negative for GPT-6 | Direct click under about 80% gains at least 10 points for at most 1.5x time |
| 10 | OCR helper process for poor trees, warmed up, killable | L | Medium; only canvas and poor apps | No stall on macOS 27 after an update; stop still immediate |
| 11 | Judge model for doubtful steps, with "cannot tell" | M | Low to medium | False alarms at most 3% of right steps |
| 12 | Local grounder (Holo-3.1-4B) | L | Only for a local mode | Not in 3B |

Not recommended: numbered marks on the picture, grids, a second cloud grounder beside Haiku or Luna, choosing outline lines with a model, putting whole old screenshots in the prompt.

**Risks to watch**
- Items 2, 3 and 6 send *more readable* screen content away. Private windows, masks over password fields and the rule on what a picture may show must hold for crops and zooms, taken from the same checked frame, not from a new capture.
- Coordinates of a crop go through `Viewport` only; a crop is a viewport with another `screen` rectangle. Never clamp.
- Item 2: some gateways resize silently. Test each route with a picture of known targets at full size; on Anthropic also set `oversized_image: "error"` for pictures outside tool results.
- The user's own 27.3 permission mode for chosen apps posts no pointer events (note 07), so ids matter even more there.

**DiveSight: how to measure**

| Layer | What | Size | Metric | Cost |
|---|---|---|---|---|
| A. Reading, offline | Saved snapshots (tree + native picture) of 20-25 real apps on the Daytona Mac: Finder, Mail, Notes, Calendar, System Settings, Safari, Chrome, Pages, Numbers, Preview, Terminal, Xcode, Slack, VS Code, Notion, Discord, Spotify, Figma, a Catalyst and a Qt app; laptop and 5K size; light and dark; dialog open or not | 300 targets, 100 questions ("which total is highest?"), 60 targets that are missing, covered or disabled | Right element or point in the box; right answer; right refusal; tokens; time to first action | One model call per item; no Mac needed after recording |
| B. Single actions, live | The same apps, one action each, wrong neighbours on purpose | 100 x 3 | Right effect; **false done** (said done, was not); **false alarm** (was right, called unverified) | Daytona Mac |
| C. Whole tasks | 40 Mac tasks of 3-15 steps, plus the native tasks of MacArena | 40 x 3 | Success, all 3 runs right, steps, time, cost | Daytona Mac |

- Each repair is a switch. Run A for every switch alone, and for all together, with Haiku 5.5, GPT-6 Luna and DeepSeek 1214, plus one strong model (Sonnet 5.6 or GPT-6.2 Sol) as the ceiling. If the strong model fails as often as the cheap one, the input is the cause; if not, the model is. **That answers the user's question directly.**
- Same items for both sides, McNemar test, results also by app class and target size (under half a patch, half to one, larger). With 300 paired items, a gain of about 7 points should be visible if few items flip the other way [calc, rough].
- Split the items: tune on two thirds, report on the last third. Record accounts and content that are made up, never the user's screens, unless they agree for a given case.
- Proposed gates: named targets at least 97%, unnamed icons at least 85%, covered/disabled never clicked, false done at most 2%, false alarm at most 5%, median step not more than 20% slower than today.

### Gaps
- All gates are my proposals; set them after the baseline.
- Whether a window crop hurts tasks across several windows is unknown; test it as its own switch.
- Recording needs apps with licences and logins (Slack, Notion, Figma, Discord) on the rented Mac. The user has to provide or approve test accounts.
