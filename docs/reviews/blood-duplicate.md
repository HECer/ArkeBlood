# Duplicate paste review

The document-only reviewer requested a bounded collision policy and
UTF-16 boundaries. Use 10,000 exclusive attempts per duplicate. Only a
name collision retries. Recompute the stem when the suffix grows, keeping
dotfiles intact and never splitting a Unicode scalar. Exercise the limit,
competing names and changed inputs.

The repository reviewer confirmed the Rust landing semantics. Keep the
existing conservative sequence check until the first completed item, even
after a failed tree leaves partial output. Stop and sequence checks also
apply between collisions. Preserve the count and clipboard for same-parent
cut skips. Suppress the move dialog if all items already reside there.
Only advise reselecting after an actionable failure or conflict. Verify
that a skipped first item never bypasses the pre-write sequence check.

Both independent reviews used fresh context. Check elapsed time in a
disposable release host before choosing the retry strategy.
