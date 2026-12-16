# Working in this repository

## Commits

- Commit as the repository owner, never as Claude. Before the first commit
  in a session, run:

  ```sh
  git config user.name "Graham Middleton"
  git config user.email "5668523+gmiddleton@users.noreply.github.com"
  ```

- Do not add `Co-Authored-By: Claude`, `Claude-Session:` or any other
  Claude or AI attribution line to commit messages.
- Do not add "Generated with Claude Code" or similar lines to pull request
  descriptions.

## Project

Read `HANDOVER.md` first: it has the goals, decisions, current state and
next steps. The app is Android only for now.

## The demo in the README

`docs/demo.gif` shows the app being used: tap Transcribe, open the
transcript, tap Summarise, see the summary. When it is recorded again:

- Speed up every stretch where the screen only shows a progress bar
  (transcribing, summarising, downloading a model) so that each lasts about
  5 seconds. Leave the taps and the results at normal speed.
- While a stretch is sped up, show a fast-forward icon (two triangles on a
  dark rounded badge) in the top right corner of the video, and only then.
- No idle time: the first tap comes about a second after the video starts.
- Say in the README caption that those waits are shortened.
- Show the owner the new demo and wait for a yes before pushing it.
