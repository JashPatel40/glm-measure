# Local storage and updates

Measurements and inspections use JSON snapshots in app-private storage. Pending records support recovery after interruption. Assigned readings retain a capture snapshot independently of history edits. Restore merges records and can require a retry after a partial write.

Keep `com.example.glm_measure`, the signing identity and an increasing version code for in-place updates. Export before a signing transition; the one planned transition is the move from the debug key to the release key (see `docs/RELEASE_PROCESS.md`). Test migrations against copies of earlier records. Reverting code does not revert stored data.
