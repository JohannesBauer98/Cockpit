# AppShell

Compose the document, reporting, market-data, authentication and file-dialog services here. Only the shell imports all feature targets. Keep AppModel below 200 lines; command implementations and task lifetimes belong to their owning service.

Opening a portfolio starts one background refresh of historical and latest quotes for active securities with configured feeds. History requests revisit four weeks, or start at the last saved historical quote when it is older. Reloads, recalculations and selecting the already open file do not start another request. Downloads are discarded if the document identity or revision changes.

After retrieval, active securities need attention if they have no usable quote or their newest historical or latest quote is more than three calendar days old. Friday quotes remain current through Monday. Provider warnings and invalid data also appear in the global quote notice, with actions to review sources or retry. Empty responses with recent stored data stay quiet. Retired securities are excluded. This is an app freshness policy, separate from PP historical quote quality and exchange calendars.
