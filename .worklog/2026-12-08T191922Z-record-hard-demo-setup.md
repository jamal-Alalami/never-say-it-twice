# Recording the hard demo: setup

**Their words:**
can you run the hard demo check too as human and record the terminal for vidoe?

(Answers to my questions: "Install via Homebrew (Recommended)" for recording; "Typed interactive session (Recommended)" for the demo style.)

**What I did:**
- I read examples/hard-demo-check and try-plugin, and found no terminal recorder or video tool installed.
- I asked how to record and what "as human" should mean. They chose a Homebrew install and a typed interactive session.
- I installed asciinema 3.2.1, agg and ffmpeg with Homebrew.
- By mistake I ran `script` with no arguments, which wrote an empty `typescript` file into the repo. I deleted it.
- I created a fresh hard demo project at ../nsit-hard-demo-video with examples/make-hard-demo.
- I wrote examples/record-hard-demo (asciinema records, then agg and ffmpeg render a GIF and MP4) and examples/record-hard-demo.exp. The expect script types the hard-demo prompts into ./try-plugin over two sessions, then shows `nsit recall`, the files and the CLAUDE.md block. It starts Claude with the same allowed tools as hard-demo-check, turns off AskUserQuestion, declines any permission prompt with Esc and stops at a trust prompt. It never approves anything.
- The demo folder isn't trusted by Claude Code yet. I can't accept that for them, so I opened ./try-plugin on it in a Terminal tab for them to accept.

**Files changed:**
examples/record-hard-demo (new), examples/record-hard-demo.exp (new)

**Where it stands:**
Waiting for them: accept the trust prompt in the Terminal tab, type /exit, and tell me. Then I run the recording (about ten minutes of Claude use) and render the video.
