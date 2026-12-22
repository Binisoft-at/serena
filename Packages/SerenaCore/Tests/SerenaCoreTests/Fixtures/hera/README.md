# Hera fixture (Serena → Hera sleep file, format v1)

`sleep.json` is the file Serena writes to `<group.at.binisoft.shared>/Serena/hera/sleep.json`, byte for byte:
one line, compact, keys sorted, slashes not escaped, **no trailing newline** (the test strips one if an editor
adds it). The format and a reader to copy verbatim:
`Packages/SerenaCore/Sources/SerenaCore/HeraSleepFormat.swift`. Values invented but consistent: two nights
(21 Dec. from the diary without stages and latency, 22 Dec. from Apple Health), tonight's need for 23 Dec.

`HeraTests.swift` builds the same file from hand-made nights (`HeraFeed`) and compares the bytes.
