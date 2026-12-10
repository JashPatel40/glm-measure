# Local storage and updates

Measurements and inspections use JSON snapshots in app-private storage. Pending records support recovery after interruption. Assigned readings retain a capture snapshot independently of history edits. Restore merges records and can require a retry after a partial write.

Keep `com.example.glm_measure`, the signing identity and an increasing version code for in-place updates. Export before a signing transition. Test migrations against copies of earlier records. Reverting code does not revert stored data.
