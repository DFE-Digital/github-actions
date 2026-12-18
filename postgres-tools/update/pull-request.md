Pod based backup with central action
## Context

This change is to align the backup workflows with central backup actions (currently in testing). A corresponding change in the central action moves logic for deriving parameters out of the action to the service (this change).

[github-actions PR](https://github.com/DFE-Digital/github-actions/pull/279)

## Changes proposed in this pull request
- recipe in Makefile to export variables to Github environment variables which are then used to set values for the backup workflows.

## Guidance to review
Evaluate backup and restore workflows.
https://github.com/DFE-Digital/apply-for-teacher-training/actions/runs/46009841827/job/140542246834
