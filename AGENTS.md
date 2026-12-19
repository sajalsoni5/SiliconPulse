# Require approval before changes

This rule applies throughout the repository, including to this file.

1. Use only read-only inspection until the user approves a proposal.
2. Show the user what you plan to change and why. List each affected file or resource, describe the exact edits or show a proposed diff, and disclose any commands that will change state and their effects.
3. Ask for explicit approval and wait for the user's reply. The initial task request and silence do not count as approval.
4. Make only the approved changes. If any additional change becomes necessary, stop, show the revised proposal, and obtain fresh approval before proceeding.

This includes creating, editing, moving, or deleting files, running builds or tests that write files, installing dependencies, changing settings, and modifying Git state.
