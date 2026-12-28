# Does a sentence in the prompt bring answers into the form asked for?

2026-12-27, `sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214`, the app's own prompt and request, no picture, a made-up shop (`eval/answers/make.py`),
12 questions three times each, old and new in turns. Code judges. **A very small sample, one model, one screen.**

Tried: "Begin with the answer itself, **give it in the form asked for, and only what was asked**."

        without: 36 answers, right 35, in the form 34, words 21, median 0.5 s
      yesno right NOT the form: 'Yes. Saturday had 96 customers and Sunday had 63.'
      yesno right NOT the form: 'Yes — Saturday had 96 customers, Sunday had 63.'
      short nothing form: ''
        with   : 36 answers, right 36, in the form 34, words 20, median 0.5 s
      paragraphs right NOT the form: '**Corner Bakery — Week 31**\n\nSaturday was the standout day at 96 customers and €744, the best day since May, and Friday was strong too at 72 customers and €538.'
      two right NOT the form: 'The oven stood still on Tuesday from 9 to 11, when the shop was open; otherwise Saturday was the best day since May, though rye bread sold out on four days and '

No difference that could be seen: this model keeps to the form without being told. The sentence is **not** in the prompt. To be asked again with
weaker models and with real screens (P3B-D), where there is room to improve.
