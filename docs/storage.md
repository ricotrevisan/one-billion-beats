# Local room storage

Use one running application per data directory, on a local filesystem with
atomic rename and directory sync. The default is `data/` relative to the
working directory. For a different location, use e.g.
`BEATS_DATA_DIR=/var/lib/beats mix phx.server`. Tests run in memory except
for isolated temporary directories.

Only a changed room creates a snapshot. Clearing its last cell keeps the
revision. Before broadcasting or acknowledging an edit, the writer syncs the
new file, atomically renames it to `<id>.room` and syncs the directory.
After a restart it reads the snapshots into memory and creates a fresh epoch;
reconnect before retrying an interrupted edit, which may already be saved.
The store admits up to 8,192 distinct saved rooms. A cleared room keeps
its slot. At capacity new patterns are refused; existing ones stay editable.
Nothing is silently evicted. This is a limit on application-created files,
not an OS quota or a guarantee that disk space is always available.

Both interfaces share one fixed-window budget per monotonic second: 120
changes total, 40 in a single room and four newly allocated rooms. Only
actual changes consume this budget; a burst can cross a window boundary.
These are service limits, not per-person quotas. The test-only in-memory
store bypasses them for the historical benchmarks. HTTP edits return 429
when limited or 507 at capacity; LiveView reports the same refusal in the UI.
Try again after the next window or use an existing room when storage is full.

When a listener has 64 queued messages, the sender queues a single resync
marker instead of more deltas until that listener resumes. The listener
requests a fresh snapshot, so a paused tab can catch up without another edit.
This bounds pending room notifications, not OS or proxy buffers.

Stop the application before backing up or restoring the directory. Temporary
`.room.tmp` files are ignored. If a snapshot fails validation, startup fails
with its path: restore the file from backup rather than discarding edits.
To start empty, point the app at a new directory.
