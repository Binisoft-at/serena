# Hera fixtures (Serena ↔ Hera, format v1)

## sleep.json

`sleep.json` is the file Serena writes to `<group.at.binisoft.shared>/Serena/hera/sleep.json`, byte for byte:
one line, compact, keys sorted, slashes not escaped, **no trailing newline** (the test strips one if an editor
adds it). The format and a reader to copy verbatim:
`Packages/SerenaCore/Sources/SerenaCore/HeraSleepFormat.swift`. Values invented but consistent: two nights
(21 Dec. from the diary as one sleep block, so without stages, latency and – since `scoreVersion` 2 –
continuity: duration 83 and timing 86 give 84; 22 Dec. from Apple Health with every part), tonight's need for
23 Dec.

`HeraTests.swift` builds the same file from hand-made nights (`HeraFeed`) and compares the bytes;
`diaryNightFollowsTheFormula` checks the diary night against `SleepScore`. When `HeraFeed.scoreVersion` rises,
recompute the nights here and update `scoreVersion` in the file.

## wake.json

`wake.json` is the wake-up file Serena writes on the iPhone to `<group.at.binisoft.shared>/Serena/hera/wake.json`,
next to `sleep.json` and behind the same gate, byte for byte: one line, compact, keys sorted, **no trailing
newline**. The format: `Packages/SerenaCore/Sources/SerenaCore/HeraWakeFormat.swift`; the rules that decide
`awakeAt` and `by`: `WakeSignals.swift`. Values invented: the watch alarm was stopped at 06:49 on Wed. 23 Dec.,
the file was written two seconds later, the next alarm is the regular one on Thu. 24 Dec. at 06:45. Only sign
times and the alarm plan, never an Apple Health value.

`HeraWakeTests.swift` builds the same file from a wake state and the default settings (`WakeRules.file`) and
compares the bytes.

## morning.json

`morning.json` is Hera's file `<group.at.binisoft.shared>/Hera/morning.json` (Hera's `MorningFile`). Serena only
reads it, never writes it. `sends` true (a real JSON Bool) and a `writtenAt` at most 3 days old mean Hera sends
the morning message, so Serena sends none about the night. A missing file, `sends` false or not a Bool, or an
older `writtenAt` mean Serena sends her own (sleep only). An empty `sentDay` changes nothing; a file that is there
but can't be read yet (before the first unlock) means Serena waits. Values invented: Hera's settings written on
the evening of 22 Dec., its message sent at 06:54 on 23 Dec. The reader: `HeraMorningReader.swift`; tests:
`HeraMorningTests.swift`.
