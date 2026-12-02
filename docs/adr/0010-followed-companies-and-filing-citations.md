# Followed companies and filing citations

Implemented on December 2, 2026 under D132.

The bundle already contains everything needed for a reader to revisit an issuer, narrow the
event list and cite a document. The issuer's stable ID survives localization and bundle
replacement. UserDefaults stores the IDs and the News scope on each device. One model per
running app shares changes between its windows. IDs absent from a particular edition have
no visible results and can reappear when an edition includes the issuer again.

News applies the company set and filing type to eligible events before its overall limit.
Search also includes bundled periodic reports. The visible directory date and the company
shortcut use the same latest-filing lookup. The source section shares a plain-text citation
with the regulator URL. Sharing is an explicit system action chosen by the reader.

The reading preference is independent of the immutable financial data. A new edition can
therefore replace the bundle without modifying user choices. Adding remote alerts or sync
would introduce separate delivery and privacy decisions.
