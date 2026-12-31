# Pinyin search review

Two independent read-only reviewers rechecked the revised design and
found no outstanding design blocker. The document review added explicit
unknown-character preservation, negative-only exclusions and independent
length checks for full and initial forms.

The repository review identified a mixed-reading bug if a separate path
tail and name terms were evaluated against different spellings. Combine
them unless the existing parent match satisfies the tail. Ensure the saved
index prefilter is conservative. Include a regression for each engine.
Clean CI archives the Blood package and root notices. Keep both data
files there and verify the generated table without Rust.
