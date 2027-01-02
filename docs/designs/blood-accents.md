# Accent-aware search terms

Follow the smart per-word behavior of the historical Git 00edfa53 core
search and name_words. Extend text matching in the folder filter, recursive
and saved indexes, including parent path terms and Pinyin spellings. Keep
actual file names, identity, ordering, selection, extension and type
filters, command arguments, wildcard patterns and literal CLI listing
behavior unchanged. No persisted data or new settings. Roll back via Git.

An unaccented term such as resume can find Résumé. A term with a
precomposed accent such as résumé must retain it and cannot match
resume. Use existing lowercase keys and an original Blood mapping of
common Latin letters to one base character, starting with Latin-1,
Extended A and Vietnamese. Ignore runs of combining accents U+0300–036F
after an ASCII or mapped Latin letter for a plain term so cafe can find cafe with a trailing combining
acute. Preserve literal matches for terms containing combining marks.
Keep scripts outside this scope intact. Full Unicode canonical equivalence,
rare phonetic variants, sorting, highlighting and scoring remain open.

Apply per text clause including negatives, quoted, prefix, suffix, whole
and ordered-letter fallback. Try the original spelling, then a plain
version where allowed. A negative clause vetoes a match, including
negative-only queries and negative matches on any Pinyin spelling, even
when the real leaf matches directly. Require all positive name terms to match within
the same spelling. A recursive plain path leaf must work with inherited
parent hits. Match both sides of the last separator at the same place
with independent accent sensitivity. For café/résumé/file, inherited
café/resume and cafe/résumé both match, but café/resume cannot match
cafe/résumé/file. Cover each path on the real leaf and on spellings.
The snapshot prefilter must never prune a valid hit.
Keep ASCII-only candidates on the existing path. Avoid per-clause
allocation for ASCII or repeated stripping of a candidate within a form.
Never convert a nonempty query into an empty matcher.

Port reference cases and test mixed accented and plain terms, negation,
quotes, anchors, Pinyin with accents, multiple combining marks, standalone
marks, non-Latin bases with marks, emoji, other
scripts, wildcard and extension boundaries. Verify stored and reused
indexes, live scans, original names in desktop results, historical
release comparison on shared cases and private desktop regressions.
Document known differences and compare release throughput.
