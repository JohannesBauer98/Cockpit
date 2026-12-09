# AppSession

The authoritative document session, local portfolio catalog and bounded PDF loading for both application shells. The shells supply presentation and lifecycle hooks; the session coordinates portfolio IO and SQLite.

Interactive saves, history changes and backup exports use a serial background writer. The writer owns a SQLite connection for the active portfolio and reuses the previous state's encoded fields after checking its reference against the database. It checks the file identity before using that connection and drops it when the document session changes. A new portfolio is created and loaded on a background queue before the session activates it. After a local commit the session applies the result on the main actor. The writer also takes the SQLite snapshot for a linked portfolio. File coordination and publication use that snapshot outside the writer queue so further edits can commit locally.
