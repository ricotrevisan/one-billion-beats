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
Startup time and memory grow with the number of rooms ever edited.

Stop the application before backing up or restoring the directory. Temporary
`.room.tmp` files are ignored. If a snapshot fails validation, startup fails
with its path: restore the file from backup rather than discarding edits.
To start empty, point the app at a new directory.
