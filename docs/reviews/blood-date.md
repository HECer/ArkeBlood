# Modified time search review

Two fresh read-only reviewers rechecked the revised design. Neither
found a remaining design blocker. The document reviewer requested
explicit boundaries for relative periods, reversed ranges and the
last calendar year. Use the same half-open interval operations as
the Rust reference, including its surprising open-ended comparisons.

The repository reviewer identified the eight-word identity contract,
the distinction between skipping unknown times and invalidating roots
on probe failure, and the risk of dropping a matching child when its
parent fails the filter. Keep time separate from the proof, and enqueue
children before testing a folder. English-only date words and stricter
calendar and duration validation are known differences.
