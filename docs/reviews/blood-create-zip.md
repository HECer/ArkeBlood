# ZIP creation review

Two independent read-only reviews covered the proposal alone and its
fit with Git `00edfa53`, the Blood desktop and native Windows helpers.
Both reviewers checked the revised design and found no remaining
material design blockers. Implementation and runtime checks are pending.

- Require a stable, fully listed selection, explicit confirmation and
  cancellation during enumeration. Clear a filter hiding the completed ZIP.
- Match the reference suffix sequence and specify behavior on exhaustion.
- Check alternate streams on files and directories. Mark output before
  writing bytes and preserve the strongest zone. Fail on unreadable or
  malformed markers and test the published stream.
- Use bounded independent reads and writes. Re-enumerate with fresh
  directory handles and detect changes after the first pass.

Start with stored entries so new archives fit the existing reader and
extraction limits. Compression and the other formats remain open.
