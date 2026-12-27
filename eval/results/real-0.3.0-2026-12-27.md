# 0.3.0 with a real model, 27 December 2026

The installed app (build 694, f05904b) on the rented Mac (macOS 26.6, 1280 × 800), typed into its bar, with DeepSeek V4.1 Flash 1214 at Sybil. Made-up content only. **One run of each: this shows that it works, and nothing about how often.**

| Task | What came of it | Time from Return | Steps |
|---|---|---|---|
| "The page in Safari shows three leads in a table. Which budget does each of them have? …" | Right: 30,000, 12,000, 4,500, as a table, and two paragraphs. The answer grew and nothing in it changed ([pictures](../../docs/screens/0.3.0/answer-arrives.jpg)) | about 4 s to the first words, 6 s to the end | 1 |
| "Open Calculator and work out 18% of 249" | Right, by clicks | 17 s | 10 |
| "On the page in Safari, press the button 'Send to accounting'." There is none | It pressed nothing, saved nothing, and said where it had looked ([picture](../../docs/screens/0.3.0/cannot-be-done.jpg)) | 41 s | 7 |

**A first round before it is not in the table.** An old notification lay over the page, Safari had tabs of our tests, and Calculator stood half behind the Dock. There the question was answered well, too. The calculation got as far as "=", which the Dock covered, and refused to click there. Then I typed the third task too early, which corrected the second one, as it should. It ended with "Gave up: no progress after 4 attempts". It never said that something was done which was not.

**Found on the way:** over "I couldn't find a … button" stood "Done" with a tick. In 0.3.0 it still does; repaired for the next version (`AnswerText.beginsWithNo`).
