# P3B-H: it works while you speak (under way)

**Done, on Linux:** a repair word anywhere drops early work; times per sentence without content (`SentenceTimes`); **the next step of a task waits while somebody speaks** (`TaskRunner.holdForWords`), at most 30 s, and until the sentence has been read. "And also …" is added and cancels nothing (`TaskRunner.add`); everything else is a correction as before. When in doubt it is a correction: that costs one turn of the model and never does something nobody wants any more.

**On purpose not changed:** with the talk key held the whole task still pauses, and the turn is cancelled. The keys for speaking are modifiers (fn, right ⌥, right ⌘). A step that types while one of them is down could become a shortcut.

**Not done:** preparation at key down (connection, a look without a picture; has to be measured), drafts in shadow mode, the 300 sentences, the switch in Settings.

`swift test --filter VoiceTests`: `theNextStepWaitsForTheWords`, `aSentenceThatComesToNothingHoldsNothing`, `aStopDoesNotWaitForTheWords`, `onlyWhatPlainlyAddsIsAnAddition`. Planted fault: without the wait, the first three fail.
