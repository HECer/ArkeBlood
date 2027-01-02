# Windows clipboard paste review

The independent specification and repository reviewers both identified
overlapping sources and mapped drive handling. Reject repeated object
identities and source ancestors in both orders by walking NTFS parents
against the set of selected directory IDs. Filter DOS device mappings
before asking for the drive type. Refresh both visible panes after moves.

The repository review also located a timing window between opening the
handles and the first write. Keep checking the sequence at the mutation
boundary through any initial collisions. The document review requested
explicit conflict order and cut handling. Process in displayed clipboard
order. First successful writer wins for Skip. Keep both tries numbered
names. Clear only when every item moved and the sequence still matches.
On partial success direct users to select remaining sources again.
