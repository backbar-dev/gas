---
title: Privacy, retention and deletion
summary: What the app holds about people, who can see it, where it is kept, how long it is kept and how it is deleted.
weight: 5
---

The app's privacy policy is published at `/privacy`. This page restates the
same rules for the people who decide them, and the two must change together.
If `backbar.yaml` sets `data.class` to `none`, say here that the app holds no
personal information and why.

## What the app holds

| Information | About whom | Who can see it |
|---|---|---|
| Replace this row | | |

## Where it is kept

The server keeps the app's database and makes a separate copy for backup.
The server's compliance pack describes the backup arrangements. List every
outside service that receives any of the information. The
[connections](connections.md) page uses `backbar.yaml`.

## How long it is kept

Deleted information can remain in the database file until SQLite reuses
the space. A new backup can still contain that information and keep it
for the backup retention period.

State each retention period, including the one for backups. Explain how
a person can ask for their information to be corrected or deleted.
