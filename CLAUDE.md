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
next steps. The app is for Android, plus Mac and Windows versions (`macos/`,
`windows/`) that build in the workflow but had never been run on a Mac or
on Windows when they were added.

## The demo in the README

`docs/demo.gif` shows the app being used, in this order: tap Transcribe,
watch the progress bar, open the transcript, tap Summarise, watch the
"Summarising" bar, see the summary. When it is recorded again:

- Record the app's own code in a phone-sized window on a computer (824 by
  1784 pixels), with no Pocket connected, using the 43-second recording of
  the two butchers. Start from that recording saved but not yet
  transcribed, and with the summary model already downloaded.
- No idle time: the first tap comes about a second after the video starts.
- Speed up every stretch where the screen only shows a progress bar
  (transcribing, summarising, downloading a model) so that each lasts about
  5 seconds. Leave the taps and the results at normal speed, and hold the
  finished summary on screen for several seconds at the end.
- While a stretch is sped up, show a fast-forward icon (two white triangles
  on a dark rounded badge) in the top right corner of the video, and only
  then.
- Do not record until the summary has really appeared; check the last frame.
- Save it as a GIF 412 pixels wide at 10 frames a second.
- Say in the README caption that the waits are shortened and what the
  fast-forward icon means.
- Show the owner the new demo and wait for a yes before pushing it. The
  rule itself, or other files, can be pushed without waiting.
