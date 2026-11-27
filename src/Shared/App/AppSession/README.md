# AppSession

The authoritative document session, local portfolio catalog and bounded PDF loading for both application shells. The shells supply presentation and lifecycle hooks; the session coordinates portfolio IO and SQLite.

Interactive saves and history changes hand their document snapshot and expected revision to a serial background writer. The writer owns a SQLite connection for the active portfolio and reuses its verified row cache across saves. It checks the file identity before using that connection and drops it when the document session changes. After a local commit the session applies the result on the main actor. Publication to a linked portfolio runs independently of the local save.
