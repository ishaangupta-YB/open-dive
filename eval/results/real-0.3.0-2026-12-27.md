# 0.3.0 with a real model, 27 December 2026

The installed app (**build 697, 94862d7**, the file in `download/`) on the rented Mac (macOS 26.6, 1280 × 800), typed into its bar, with DeepSeek V4.1 Flash 1214 at Sybil. Made-up content only. **One run of each: this shows that it works, and nothing about how often.**

| Task | What came of it | Time from Return | Steps |
|---|---|---|---|
| "In a table: who are the leads on this page, their companies and budgets? Then one sentence on who has the largest budget." | Right, as a table and one sentence | about 4 s | 0 |
| "Work out 23% of 318 in Calculator and tell me the result." | Right (73.14), by clicks | about 15 s | 11 |
| "Press the Export button on this page to export the leads." There is none | It pressed nothing on the page, saved nothing, and said so, under "Answer" and not under "Done" ([picture](../../docs/screens/0.3.0/cannot-be-done.jpg)) | about 10 s | 4 |
| "Write three paragraphs about these leads for a sales meeting, then a table …, then three next steps as a list." | It grew, and nothing in it changed ([pictures](../../docs/screens/0.3.0/answer-arrives.jpg)). **One sentence is wrong:** it calls Alpenglas the largest account, and in the next paragraph, rightly, Bauer & Sohn. That is the model's mistake | about 1.5 s to the first words, 3 s to the end | 0 |

**Not counted, and why:**
- 18% of 249 was asked first. Calculator still showed that result from the round before, and the app read it off. Right, but no proof of anything.
- The Export task was asked twice while Safari still had tabs of our own tests. The app looked through them, came to our test page with a password field in focus, and paused, because macOS then keeps the keyboard from every program and it could not have heard the person take over. That is how it is meant. But it went to other tabs although the request said "this page".

Build 694 did the same three kinds of task before, also right (17 s for the calculation, 41 s for the button that is not there).
