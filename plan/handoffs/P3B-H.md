# P3B-H: it works while you speak (under way)

**Done, on Linux:** a repair word anywhere drops early work; times per sentence without content (`SentenceTimes`); **the next step of a task waits while somebody speaks** (`TaskRunner.holdForWords`), at most 30 s, and until the sentence has been read. "And also …" is added and cancels nothing (`TaskRunner.add`); everything else is a correction as before. When in doubt it is a correction: that costs one turn of the model and never does something nobody wants any more.

**The gap that a flaky test showed:** between the end of a sentence and its final words the hold was gone for a moment, and one step slipped through. It now lasts until the words are there, at most 2 s (`noStepSlipsInBeforeTheFinalWords`; with 0 s it fails).

**The connection is opened when they begin to speak** (`ModelFactory.greet`): the front page of the address, without key, words or name of the model, and only if they have agreed to that receiver. Opening one took 7 to 10 ms from the rented Mac to OpenRouter and OpenAI, 190 ms the first time, and 255 to 310 ms to Sybil across the ocean. What it saves on a home line is not measured.

**On purpose not changed:** with the talk key held the whole task still pauses, and the turn is cancelled. The keys for speaking are modifiers (fn, right ⌥, right ⌘). A step that types while one of them is down could become a shortcut.

**Not done:** a look without a picture at key down (has to be measured), drafts in shadow mode, the 300 sentences, the switch in Settings.

`swift test --filter VoiceTests`: `theNextStepWaitsForTheWords`, `aSentenceThatComesToNothingHoldsNothing`, `aStopDoesNotWaitForTheWords`, `onlyWhatPlainlyAddsIsAnAddition`. Planted fault: without the wait, the first three fail.
