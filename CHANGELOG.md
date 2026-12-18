# Changelog

## 1.0.30 — 2026-12-18

**Meeting templates.** Your notes now follow a template. Thirteen ship with
Griasa: General (the notes you had before), 1-1, Interview, Team status sync,
Introduction, Goals / KPI review, Partner / vendor call, Release readiness /
daily, Sales call, Customer / user interview, Retrospective, Decision / design
review and Investor / board. The "who was on the call?" screen has a Notes
template picker and says why one was chosen: the calendar title, "same as last
time" or two people. With that question switched off, Griasa picks from the
calendar alone. Pressing Transcribe also remembers the choice for that
recurring meeting.

**Since last time.** When the template asks for it, after the Summary, the
notes say what happened to the previous meeting's open promises, decisions and
open questions: done, moved or not raised, with a quote from this meeting for
done and moved. The previous meeting is the last one in the same recurring calendar
series, otherwise the last one with exactly the same people in the past 60
days. If there is none, the block is left out. A meeting counts as earlier by
when its notes were saved, not when the recording started.

**Change the template afterwards.** In History, the template menu on a meeting
rebuilds only the notes with another template; the transcript stays as it is.
Picking a template there also remembers it for that recurring meeting. The
previous version is kept and Restore previous version brings it back (one
level). Promises you already closed or edited stay; the ones you hadn't
touched are replaced. Edit, add, duplicate and reset templates in Settings →
AI & Actions → Meeting templates.

**Promise owners read correctly with timestamps.** When the transcript writes
the time inside the bold speaker label, owners are no longer saved as
"[mm:ss] Speaker", and your own promises are no longer counted as someone
else's.

**A check that Claude Code and Codex calls stay light.** If a CLI update
rejects one of the flags that keep your MCP servers, plugins and hooks out of
Griasa's calls, Griasa still retries without them so summaries keep working,
and now writes that to the system log. Support/cli-canary.sh makes one tiny
real call per installed CLI with the app's own flags and fails if a flag was
rejected or the call's input grew past a fixed ceiling.

## 1.0.29 — 2026-12-16

**Import your notes from Granola.** Import Notes has an Import from Granola…
button. Paste an API key from Granola (Settings → Connectors → API keys) and
Griasa reads your notes through Granola's documented API: the summary, the
notes you typed, the attendees, dated by when the meeting was scheduled.
Transcripts and promise-finding are optional and off by default. Notes already
imported are skipped. The key stays in your keychain and goes only to Granola.
Granola gives API keys on its Business and Enterprise plans, and returns only
notes that have a summary. History now keeps 2000 entries instead of 500, and
an import only fills free room: it never pushes out your own meetings.

**Lighter Claude Code and Codex calls.** With Claude Code or Codex as the AI
provider, every request used to load your whole setup: MCP connectors,
plugins, skills and hooks. Griasa now starts them without it, so a summary
sends a fraction of the tokens it did and no session file is written per
call. Your login is unaffected. An older CLI that doesn't know the new options
gets the previous ones.

**See what Griasa connects to.** `Support/privacy-check.sh` watches the
running app and the helpers it starts, and lists every connection that leaves
this Mac. The README explains what a clean result shows and what it doesn't.

**Live transcript no longer turns upside down.** During a recording the
lines of the live transcript could be drawn upside down while their
"You / Them" headers stayed upright. The lines are now drawn the same way as
the headers, and a Copy button above the transcript copies it with the notes.

**AI settings in one tab.** AI assistants (MCP), Let assistants add to Griasa
and Search by meaning moved from System to AI & Actions, next to the AI
provider and the local model. System keeps permissions, updates and support.

## 1.0.28 — 2026-11-30

**Choose the microphone.** Griasa used to record from whatever macOS had as
its default input and never said which one that was, so a call app's virtual
device, an iPhone or a closed laptop could become the input and your side of
the meeting came out empty. The menu bar panel now shows the microphone under
the recording button and lets you pick another one; System default stays an
option. A chosen microphone that is unplugged falls back to the default, and
the panel says so. While recording, it shows whether the microphone is picking
up sound, and after fifteen seconds of nothing it suggests picking another one.

**Your side of the meeting on the built-in microphone.** The MacBook's
built-in microphone sometimes delivers its sound as three separate channels,
and preparing such a recording for Whisper turned all of them into silence,
so the meeting came out with only the other side. Griasa now keeps the first
channel, which carries your voice. Meetings already recorded that way can be
transcribed again with `Griasa --transcribe <folder>`. Thanks to
[Zakhar Petukhov](https://github.com/zakhar-petukhov) for finding and fixing it.

## 1.0.27 — 2026-11-06

**Meetings by who was in them.** History has a people menu under the project
picker: pick one person or several, and with several, choose whether every one
of them or any of them was there. Assistants get the same through
`search_meetings`: `people` takes one name or a list, and `match` is `all` (the
default) or `any`. Any spelling or alphabet works, a first name finds the full
name, and a name nobody in Griasa has comes back as `unknown_people`, so an
empty answer is not mistaken for "never met".

**Updates are noticed while Griasa runs.** It used to look for a new version
only when it started, and Griasa sits in the menu bar for weeks, so an update
could go unseen. It now checks once a day while it runs, and never shows the
window during a recording. A copy installed with Homebrew gets *Update with
Homebrew*: Griasa quits, Terminal runs `brew upgrade --cask griasa`, and Griasa
opens again when it is done, so Homebrew keeps track of the installed version.

**Settings fit again.** With the iPhone tab added, Projects and System had
slipped behind a `>>` button. The window is wider, so all eight tabs show, and
the iPhone tab says what each switch does before it is turned on.

## 1.0.26 — 2026-11-03

**From the iPhone, hands-free.** Settings → iPhone → *Take notes and
recordings from iCloud Drive*: Griasa watches iCloud Drive → Griasa → Inbox and
files whatever arrives as a meeting, so the promises in it land in Commitments
and the people it names get them on their pages. A text file is a note; a
recording is turned into text on the Mac, and one longer than three minutes —
a call — is written up with a summary. Three ways in from the phone: a "Griasa
note" Shortcut (Dictate Text → Save File), which works from the car with "Hey
Siri, Griasa note"; Voice Memos → Share → Save to Files; and a call recorded on
the iPhone, from Notes the same way. Read files move to Inbox → Imported.

**Your promises in Reminders.** Settings → iPhone → *Keep my promises in
Reminders* puts your own promises with a date in a "Griasa" list in Apple
Reminders, so they are on the iPhone, the Watch and in CarPlay's Siri. Tick one
there and it closes in Griasa; close it in Griasa and it is ticked there; reopen
it on either side and the other follows. Anything added to the list — "Hey
Siri, add send Ivan the deck to my Griasa list" — becomes a promise. Overdue
promises older than a week stay off the phone.

**Griasa on the desktop.** A "Griasa — Today" widget for the desktop and
Notification Center, in three sizes: the next meeting and the overdue counts;
the same with your and your team's top overdue items; or the whole day —
meetings, overdue, due today, late from your team, decisions to look at again.
It reads a small file the app writes into a shared folder whenever the brief
changes — no network, no model, no access to your history — and a click opens
Griasa on the matching tab. Right-click the desktop → Edit Widgets… and search
for Griasa.

**Today is easier to reach and says more.** The menu has a Today button next
to History, so the tab is a click away even when no brief banner came up. The
buttons under the brief are now small cards that show what is in each part:
open and overdue promises, decisions to look at again, your reports and how many
are late, the next meeting's time, a timer while recording, and so on.
`griasa://open/<tab>` links open a tab from anywhere.

**Today turns over at midnight.** The brief on the Today tab and in the widget
moves to the new day as soon as the date changes, instead of showing yesterday
until the next refresh or the morning brief.

**Close promises from Prep.** Ticking a promise on the Prep screen before a
call now shows at once: the circle turns into a green check and the line is
struck through, and a second click opens it again. It was already closed in
Commitments before, but the row did not change, so it looked as if nothing had
happened.

**Every permission in one list.** Settings → System → Permissions now lists all
nine kinds of access Griasa uses — microphone, speech recognition,
accessibility, screen recording, calendar, reminders, notifications, Notes
automation and iCloud Drive — each with what it unlocks, whether it is granted,
and a button that asks for it or opens the right pane of System Settings. The
list updates by itself when an answer is changed there.

**What's new, and where to start.** After an update, Today shows what the new
version adds, each with a button to it, until you dismiss it. A new install
gets "Start here" instead: record or import a first meeting, allow Calendar,
mark your team. Steps already done show a check.

## 1.0.25 — 2026-11-02

**Today, and the morning brief.** A new Today tab is the screen to start from:
today's meetings with what you and each table owe each other, your overdue
promises and what is due today, what your team owes you and is late on,
decisions to look at again, and promises that look done — then every part of
Griasa as one-click buttons, so features that hide behind a hotkey or a menu
item are in plain sight. Every morning (8:00 on weekdays, configurable in
Settings → Meetings → Morning brief, or the first minute after it that the Mac
is awake) a banner sums the day up and opens Today without taking focus. The
brief is built from what Griasa already keeps, with no model and nothing sent
anywhere. With *Also write it to Apple Notes* on, the same brief is written to
the note "Griasa — Today" so it is on your phone; macOS asks once for permission
to use Notes.

## 1.0.24 — 2026-11-01

**Decisions.** After each meeting Griasa also keeps the decisions taken in it:
what was settled, the reason, who made the call, the options not chosen, and the
words it was decided in (a decision whose words are not in the transcript is
dropped). A new Decisions tab lists them with search, "look at again" dates, and
"mark as reversed"; deleting a meeting deletes its decisions. Assistants get
`list_decisions` and a decisions section in `get_context`, and the weekly review
prompt includes the week's decisions. On the new decision benchmark the local
model finds 58% of the marked decisions at 42% precision, the cloud reference
73% at 58%; a list from a local model is noisier, and a wrong entry is one
right-click away from gone.

**My team.** Switch on *Reports to me* for a person in People, and the My team
tab shows what each of your reports owes you, overdue first, with when you last
met. *Nudge* copies a short check-in about those promises, in Russian, Ukrainian
or English to match them. `list_commitments` takes `team_only` for assistants.

## 1.0.23 — 2026-11-01

**Conversations.** A new tab imports chat history (today a Telegram Desktop
export: only the chats you tick, and the period you pick) into a local database
that only your account can read. Griasa reads each day with the model you
already use: a short summary, and the promises made in it, owned by the exact
author the export names (a chat account you link to a person moves their earlier
promises to that person). Search covers every message, *Delete chat* erases a
chat, its summaries and its search index, and a day that could not be read can
be retried. What an assistant or the local `POST /conversations` endpoint offers
is review-gated: it waits, unread, until you accept or reject it, at most 14
days. An organization can set `conversationsEnabled`, `conversationIngestEnabled`
and `conversationRetentionDays` (messages and waiting batches older than that are
removed; summaries and promises stay), and forcing `mcpEnabled` off closes the
add door too.

**Let assistants add to Griasa, behind a switch.** Settings → System has a new
*Let assistants add to Griasa* switch, off by default and closed by the
organization's `conversationIngestEnabled` key when it says no. With it on, the
MCP server lists two more tools: `add_conversation` offers a chat, and
`propose_close_commitment` suggests that a promise is done, with the sentence
that says so, in *Looks done*. A local `POST /conversations` endpoint with its
own keychain token (Copy and Rotate in Settings; local origins only, 2 MB, 30
requests a minute) takes the same batches. Whatever arrives waits in a review
list in the Conversations tab until you accept it, and unanswered batches expire
after 14 days. Nothing can be changed or deleted this way, and no promise is
closed without you.

**Retention for chats.** When an organization sets `conversationRetentionDays`,
stored chat messages older than that are deleted at launch and once a day;
summaries and promises are kept. The three conversation keys now show as locked
in Settings when a profile sets them.

**Search finds meetings by their words.** `search_meetings` and the topic view
of `get_context` used to look for the query as one exact phrase, so "auth
migration" missed "migration of auth" and «миграция авторизации» missed
«миграцию авторизации». Now each word is matched on its own, in any order and in
any grammatical form (Russian, Ukrainian and English endings), where a word
begins. Meetings with every word come first, best matches first, and each result
carries a short `matched` excerpt that shows why it was found, without the
transcript.

**Search by meaning, optional and local.** *Settings → System → Search by
meaning* downloads a 634 MB model (bge-m3) that runs on this Mac only. Griasa
then cuts every meeting into pieces of about 800 characters, keeps their vectors
in `search.sqlite` (readable only by your account; re-made when a meeting
changes, removed when it is deleted), and `search_meetings` and the topic view of
`get_context` rank by meaning and by words together. An English question finds a
Russian meeting, and a paraphrase finds the words actually said. On the public
search benchmark the answer is in the first five results for 81% of queries,
against 60% for word search. Without the model, or while it is not answering,
word search answers as before; a search never waits for the model more than ten
seconds. A switch pauses it, *Remove model and index* deletes both, and an
organization can turn it off with `semanticSearchEnabled`.

**Everything about someone in one call.** A new MCP tool, `get_context`, gives
an assistant what Griasa knows about a person, project or topic within a size
budget: the open promises in both directions (overdue first, with their quotes),
recent meetings with summaries, and for a person the next meeting with them.
Four ready-made prompts appear in clients that show MCP prompts: prepare for the
next call, the weekly review, a follow-up after a meeting, and what I owe
someone.

**One plugin for every assistant.** The repository is now a Claude Code
marketplace (`/plugin install griasa --marketplace Stari-am/griasa`) and a
Gemini CLI extension. The plugin carries a skill that tells an assistant which
Griasa tool answers which question, and the same local bridge as the Claude
Desktop extension, so no token goes into any configuration. The README lists
how to connect ChatGPT desktop and Codex, Cursor and VS Code.

## 1.0.22 — 2026-10-26

**Remind me notices promises.** Select "Иван: скину схему до пятницы" in a chat and
press ⌃⌥⌘R: next to the reminder, Griasa offers to track it as Ivan's promise, with a
Mine/Theirs switch to fix who owes it. A new menu item, *Track as a promise only*,
records the promise without a reminder. Nothing is added until you press the button,
and a promise is offered only when its words are really in what you selected.

**"До пятницы" means this Friday.** Deadlines in words are now worked out by Griasa
itself, not by the AI's date arithmetic, which turned "by Friday" said on a Monday
into the following Monday. Weekdays in Russian, Ukrainian and English, tomorrow,
the end of the week or month, "через 2 часа", "next Friday" and times of day are
resolved against the day they were said — for reminders, for Remind me promises and
for promises from meetings.

**Send the follow-up.** A meeting in History has a *Share* menu: *Email
participants* opens a draft in your mail app with the summary and who does what,
addressed to the participants Griasa has emails for; *Send promises to* writes one
person only their promises and yours. Griasa sends nothing — you do. A line saying
the notes were made with Griasa is added by default and can be switched off in the
same menu.

**Snippets that remember the last meeting.** `{last-meeting}` pastes the newest
meeting's summary and who does what, `{last-meeting:promises}` just the promises,
`{last-meeting:Name}` what that person promised in your last meeting with them, and
`{promises:Name}` everything they still owe.

**More for your assistant (MCP).** *list_upcoming_meetings* gives the week ahead with
what you and each attendee owe each other. *draft_followup* writes the follow-up
email for a meeting or for one person; Griasa still sends nothing. *search_meetings*
and *list_commitments* take a project, so *list_projects* leads somewhere.
*next_meeting_brief* is now *get_next_meeting_brief* (the old name keeps working for
extensions installed earlier), and every tool says more plainly what it returns and
when to use another one instead.

## 1.0.21 — 2026-10-25

**Promises read back at the end of a meeting are no longer counted twice.**
When someone reads the action items back ("Даня — план миграции с откатом,
Ваня — пуши…"), each item is matched to the promise as it was made earlier in
the call, which keeps its quote, time and owner. A promise first heard on an
unnamed "Them" line now takes the name the read-back gives it. On a long
benchmark meeting this cut the promises found by the on-device AI from 50 to 38
for 27 real ones.

**Names are matched across spellings.** "You" in a model's answer is you. "Алекс"
is "Alex", "Аня" is "Anya", "Ваня" is "Vanya", "Юля" is "Julia". A timestamp or
bold copied into a name ("[55:35] Alex") is ignored. Before, a Cyrillic spelling of
your own name could file your promises under someone else.

**A public benchmark.** `benchmark/` holds six invented meetings in Russian,
English, Ukrainian and a mix, with 141 promises checked by hand, and
`Griasa --benchmark` scores the on-device and cloud models against them.
Anyone can run it on their own Mac; no real meeting is involved.

**Install with Homebrew.** `brew install --cask stari-am/tap/griasa` installs the
app with both engines it uses.

## 1.0.20 — 2026-10-24

**The Claude Desktop extension is published with every release.** `Griasa.mcpb`
is now attached to the GitHub release next to the disk image, so MCP directories
and the official MCP Registry can list it and installers can check its hash. It
is the same extension Settings → "Add to Claude Desktop" builds, and that button
works as before. The extension now links Griasa's privacy policy.

**A written privacy policy.** [stari-am.github.io/griasa/privacy.html](https://stari-am.github.io/griasa/privacy.html)
says in one place what Griasa records, where it is kept, what goes to a cloud
provider and only when you choose one, how long it stays and how to remove it.
The README's privacy list links to it.

**The project page no longer says a new install uses Ollama or LM Studio.** It
uses Griasa's own engine; Ollama and LM Studio are still used when they are
already there.

## 1.0.19 — 2026-10-19

**Long meetings complete on the local model, and every promise keeps the words it
came from.** Meetings longer than about 20,000 characters are now read in parts on
the model on this Mac; ones over about 38,000 used to lose their start. Griasa
reads each part, merges what it found into one set of notes, and builds the
transcript itself, so nothing is cut. Promises are collected from the whole of a
long meeting too, not just its first part. For everyone, on any provider: a
promise's owner is decided by who spoke the line it was taken from, and every
promise keeps those words (with the time, when known) and shows them under it in
Commitments; a promise the meeting does not actually contain is dropped.

**Claude Desktop in one click.** *Settings → System → AI assistants (MCP)* has an
*Add to Claude Desktop* button: Griasa builds a small extension and opens it in
Claude Desktop, which asks you to confirm. The extension reads Griasa's port and
token each time it runs, so changing the token never needs a reinstall, and if
Griasa is closed, Claude says so and tells you to open it from the menu bar.
The copy-a-configuration route for Claude Code, Codex and Cursor is unchanged.
Behind it, the MCP endpoint now speaks the 2026-07-28 revision of the protocol
and still answers older clients, rejects mismatched requests with the errors the
specification names, and describes each tool (a title, that it only reads, what
it returns) so assistants pick the right one more often.

**Fix grammar & spelling actually fixes.** On the local model it used to hand
back the text nearly untouched: told to change as little as possible, it left
mistakes like "as soon as it will be available" alone. It now sees which
language the text is in. English gets a proper copy edit; Russian and other
languages get their spelling, endings and commas fixed while every correct
word, the "ты"/"вы" register and the language itself stay as written. If you
never edited this preset it updates itself; an edited one is left as it is.

## 1.0.18 — 2026-10-14

**Testing the local model works.** *Test* in Settings → AI & Actions said the
local AI model wasn't answering whenever Griasa's own engine had been idle for
ten minutes and unloaded itself; summaries and promises were never affected,
because they start the engine first. The test now does the same. The provider
menu also lists the local model first, since it is the default.

## 1.0.17 — 2026-10-13

**Local AI keeps what works, and says why when it can't start.** When Ollama or
LM Studio is the engine and it stays silent after Griasa has waited for it,
Griasa moves to a model that is already on the Mac if there is one; if the only
way on would be a download, it keeps the setup and Settings says it is not
answering, with what to do. Before, Griasa forgot it, and on a Mac where the
organization pre-approved the download it fetched a second copy of the model.
Meetings that wait for the local model are only ever summarized on this Mac,
even if the provider is switched to the cloud while one is being summarized. Dictation on a local model
again gives up after 10 seconds and uses the plain cleanup, instead of waiting
half a minute; summaries and promises still get the longer wait. When a
meeting's summary is rebuilt but its promises cannot be collected, History
now shows the new summary that is already in the meeting's file, and the
promises are collected the next time the model is ready. Griasa's own engine
waits for the previous model to quit before starting another, stops an engine
left behind by a crash instead of quietly using it with the wrong model, says
so when another program holds its port, and when it cannot start, the message
ends with the engine's own reason. The "not
enough space" card offers a cloud provider where the organization allows one,
and the note that the organization set the local server's address now sits
next to that address.

**Interrupted model downloads continue.** A model download that is interrupted — the network drops,
the Mac sleeps or Griasa quits — now continues from where it stopped instead of
starting over, and waits up to half an hour for the network to come back. After
a relaunch on the local provider it picks up again on its own, without asking a
second time, as long as the rest of the model still fits on the disk. "Not
now" and removing the model delete the partial file; moving to a cloud provider
stops the download, and the partial file is deleted at the next launch if the
provider is still a cloud one.

## 1.0.16 — 2026-10-13

**The local model sets itself up.** Since 1.0.14 a new install is on a local
model, but "local" meant installing Ollama and pulling a model by hand, and
until that was done every summary and promise failed with an instruction to go
and do it. The people this default is for do not know what a model is.

Griasa now looks at the Mac instead. If Ollama or LM Studio is running with a
suitable model, it uses that and downloads nothing. If Ollama is running
without one, the model is pulled into it, so the Mac keeps one runtime and not
two. Otherwise Griasa asks once, in plain words and with the size and the time
it will take ("Not now" waits a week before asking again), and downloads a
model into its own engine, which listens on
`127.0.0.1:8177` only and unloads the model after ten idle minutes. The model
is chosen by memory, from a small model on an 8 GB Mac up to a large one on 96
GB or more, then stepped down if the disk is short; a Mac with too little disk
for any of them is told so rather than offered a download that cannot finish.
Once set up, the model is kept: a later launch with less free disk, or an
Ollama still starting at login, does not start a second download. A model that
runs out of memory when it starts is replaced, once, by the next size down.
A model that is only slow, because the Mac is short of memory, is now waited
for instead of given up on: Griasa's own engine reports progress while it reads
a long meeting, and the wait ends only when that stops (or after 30 minutes).
If it still runs out of time, the message says the model is slow and memory is
short, instead of "no answer". Each model now needs about two and a half times
its file size in memory (16 GB for the 9B model, 32 GB for the 12B), so that
speech recognition and the apps in use are not squeezed into swap.
Every file is pinned to a commit and a checksum and verified before use.
*Settings → Local model* shows where things stand and lets an expert choose
another.

Short English jobs (dictation cleanup, classification, reminder parsing) go to
Apple's on-device model on macOS 26, which costs no download. Russian, text with
a mix of languages, and anything long or heavy go to the downloaded model:
Apple's has no Russian and a window too small to hold a reply as well.

A meeting that ends while the model is still downloading is remembered and
summarized once when the model is ready — not again if you already
re-summarized it by hand — even if Griasa was quit and reopened. That catch-up
never asks about, or uses, a cloud provider.

Ollama was also quietly cutting meetings short. Through its OpenAI-compatible
address it ignores the requested context size and uses its default, which is
4,096 tokens on a Mac with less than 24 GB of memory, so anything longer than a few minutes of talk was truncated before the
model saw it. Griasa now talks to Ollama through its native API and asks for
32k. An Ollama set up by hand with other model names keeps those names.

What does not change: a server address or model names typed into Settings are
used as typed — never replaced, never offered a download, never shown the card.
Nor is anybody on a cloud provider. Audio and text
still do not leave the Mac, and no cloud provider is chosen on anyone's behalf.
An organization can set `localModelID`, `localModelAutoDownload` and
`localEnginePreferred` with MDM (see `Support/mdm/README.md`).

**Griasa has its own menu-bar icon, and says where it is.** The icon was the
generic microphone, which is what every dictation app and the system's
recording indicator already show, and people who had just installed Griasa could
not find it. It is now a speech bubble with a waveform, and a first-run card
points at it. The card also appears when Griasa is opened again while it is
running, which is what somebody does when they cannot find it.

## 1.0.15 — 2026-10-05

**Meeting notes from other tools can be imported.** ChatGPT now records
meetings, and so do Zoom, Meet and Teams; none of them offers a way for another
app to read the result. So Griasa takes the text: *Import Meeting Notes…* in the
menu, paste or drop the notes, say when the meeting was, and answer the same
"who was there" question a recording asks — with the calendar consulted for
that hour. The notes become a meeting like any other: promises extracted, a
page for each person, the brief before the next call, the project it belongs
to. The stored notes say where they came from.

Imported notes can be weeks old, which a recording never is, so two things
follow the meeting's date rather than today's. "By Friday" is worked out from
the day of the meeting, and each promise is dated by it, so an old one is not
mistaken for new and reaches the monthly review on time. And an import older
than the latest meeting is not asked which promises it closed — it would offer
to close promises made after the conversation took place. The history stays in
date order, so an old import never becomes "last time" in a brief.

**Old recording audio can be deleted on a schedule.** Recordings keep two audio
tracks for every meeting, and they add up: audio is nearly all of the space a
recordings folder takes, and the transcript and notes made from it are a tiny
fraction. *Settings → Meetings → Recordings on disk* can now delete the audio of
transcribed recordings after a day, a week, a month or three months. The
transcript and the notes stay, and re-summarizing still works; only running
speech recognition again needs the audio.

A recording without a finished transcript is never touched, however old — for a
recording whose transcription failed or never ran, the audio is the only copy
of the meeting there is — and neither is the one in progress. Choosing a period
says how much will go before anything does, and it is off unless turned on.
Deletion is permanent: moving a hundred gigabytes to the Trash would free none
of it. An organisation can set the period with MDM (`audioRetentionDays`).

**Recordings can live with their project.** With *Keep recordings in their
project's folder* on, each recording folder moves beside its project's meeting
notes — `Documents/Griasa/Projects/<project>/Recordings/` — and follows the
meeting when it is moved to another project. Unsorted ones go to Inbox, and
turning it off moves them back. The history finds a recording again by its
folder's name whenever a folder moves underneath it: a project renamed or
deleted, or a tidy-up in Finder.

Merging a deleted project's folder into Inbox used to move only the top level
and then delete the source regardless. Harmless while project folders held
Markdown files; with recordings inside them, a `Recordings` folder already in
Inbox would have made the move fail silently and the deletion take the
recordings with it. Folders now merge recursively, a name that still clashes is
kept under a new name, and the source is removed only once it is empty.

## 1.0.14 — 2026-10-01

**A new install uses the local model.** Griasa says it keeps your meetings on
your Mac, and that was true only for people who changed it: an install that never
touched the provider picker was on Anthropic, so anybody who pasted a key had
transcripts going to a cloud vendor by default. A security review put it in one
line — announced as local, configured as cloud. The default is now a local model
through Ollama, with no address to type in first.

If no local model is running, the first AI action you take says so and how to
fix it — install Ollama, pull the model — and names the cloud as a separate,
explicit choice with its cost stated: text sent there leaves this Mac. If a cloud
provider is also available, that action asks before sending this one request
through it, and your setting stays as it is. Background work — dictation
cleanup, promise extraction, sorting into projects — never asks: without the
local model it simply does not run, and dictation falls back to its built-in
cleanup.

Nothing changes for anybody who already chose. A saved provider is kept, and an
install from before this change that holds a cloud key but never saved a
provider keeps that one too: being on the old default and pasting a key into it
was a choice, and moving that person to a model they never installed would break
every AI feature they use.

**API keys are kept in the keychain.** They used to be ordinary preferences —
plain text in a file every program running as you could read, and copied into
every backup. They now live in the macOS login keychain, encrypted at rest, and
another program asking for one gets a system prompt instead of the key.

Existing keys move across by themselves at the first launch, and each one leaves
the preferences file only after it has been written to the keychain and read
back unchanged — a key that stays in plain text for one more launch is a smaller
harm than a key that is gone. A key found in the preferences file later, typed
into an older version after a downgrade, replaces the keychain copy as the most
recent one entered.

**Speech models are checked before anything loads them.** They come from
Hugging Face, and a download used to be accepted as long as the server answered:
a file replaced upstream, cut short on the way, or altered by anything on the
connection would have gone straight to the model parser, which has a history of
memory-safety bugs. Each model is now pinned to a repository commit rather than
a branch, so it cannot change underneath the app, and checked against a SHA-256
and size written into the app before it is moved into place. A file that does
not match is not installed, and the message says which way it was wrong.

Models already on disk are checked once after the update — under a second for
the large one — and remembered until the file changes. One that fails is renamed
rather than deleted, and a verified copy is downloaded in its place.

**Companies can manage Griasa with MDM.** A configuration profile for
`am.stari.griasa` can pin the AI provider, point it at a model server the
company runs, turn the MCP endpoint off, and — with `allowCloudAI` set to false —
close every path that sends text off the Mac: cloud providers disappear from
Settings, a cloud provider saved earlier is replaced by the on-device one, and
nobody is offered a cloud fallback. Each setting a profile controls is shown as
locked in Settings, with a line saying the organization set it. A ready profile
and a short guide for IT are in `Support/mdm`.

A profile can also allow one vendor and not another: each cloud provider has
its own switch, and a vendor's API and its subscription CLI are separate ones —
a company API account and somebody's personal Claude or ChatGPT subscription are
different contracts. A provider that is closed and was already saved falls back
to the on-device one, never to a different vendor.

For everybody without a profile, nothing changes. And a switch that cannot be
read as yes counts as no, so the common profile typo closes a provider rather
than leaving it open.

**A reminder to tell people they are being recorded.** Griasa records the other
side of a call through the Mac's own audio, so only the person running it sees
a recording indicator. Whether that needs consent depends on where everybody
is, and the app cannot decide it — but it can make asking the easy thing to do.
With *Settings → Meetings → Remind me to tell everyone the call is recorded* on,
starting a recording shows a ready sentence with a Copy button, for the call's
chat. The default says the call is recorded and offers a way to object; it can
be changed.

It is off unless somebody turns it on. An organisation can turn it on for
everybody, and set the wording, with an MDM profile — and a profile value that
cannot be read as a clear no counts as on, so a typo produces one reminder too
many rather than a call nobody was told about.

## 1.0.13 — 2026-09-28

**The live panel no longer thanks everybody on your behalf.** Live notes cut each
track into short windows and sent every one of them to Whisper whole — including
the microphone windows in which you were listening rather than talking. Those
hold nothing but the room, and Whisper turns the room into "Thank you.", so the
panel showed a thank-you under your name after every block of somebody else's
speech, on a clock. 1.0.12 fixed the same thing in the finished transcript; the
live path goes around it.

A live window now goes through the same voice detector as a finished meeting.
If nobody spoke in it, nothing is sent at all, and what is transcribed is
cleaned by the meeting rules rather than dictation's. Checked against a real
microphone track: the detector finds speech exactly in the minutes somebody was
talking, and nowhere else.

## 1.0.12 — 2026-09-23

**Meeting transcripts no longer thank nobody.** A cough, a keyboard or a chair
scraping is sometimes let through by the voice detector as a short stretch of
"speech", and Whisper decodes a sub-second burst of noise as the phrase it has
seen most often in its training subtitles: "Thank you." The transcript then read
as a series of people thanking someone who was not in it.

Sent to the server on their own, those regions came back as exactly that phrase,
and neither of the server's own confidence signals could tell them apart from
real speech — the no-speech probability was zero for every region, genuine or
not, and the log-probabilities overlapped completely. So the rule is about the
whole segment: in a recorded meeting, a region whose entire text is "thank you",
"thanks" or "спасибо" is dropped. "Okay, thank you, next item" is untouched, and
dictation is untouched entirely, because there "thank you" is very often the
whole message.

That will occasionally drop a real, isolated "thank you" from a meeting. It
carries no fact, no decision and no promise, and a transcript punctuated by
pleasantries nobody said is exactly the thing that makes it unreadable.

## 1.0.11 — 2026-09-22

**The microphone was not being recorded at all, and nothing said so.** Recordings
were coming out with no microphone track on them — the meeting captured with only
the other side of the call. The cause is one cached value: `AVAudioEngine`
remembers the format of the input device it first saw, and Griasa kept a single
engine for the life of the app, so after any input device
change — a Bluetooth headset arriving is the everyday one — the engine still
described the microphone that was there at launch. The tap is then built for a
device that is no longer attached and **no audio arrives at all**.

Read out of the system log and then reproduced on demand, it fails in two
different ways, and the second is the dangerous one: with the engine at 48 kHz
against hardware at 24 kHz, `start()` threw -10868; in another attempt it
returned successfully and then delivered nothing for three seconds. Nothing
thrown, nothing logged, half a conversation recorded.

A new engine is now built at the moment the microphone is opened, which reads the
device that is actually there. The two formats are compared anyway before the tap
goes on, because recording silence is worse than refusing. And the first sound is
waited for: a tap that opens and stays silent is now reported in the menu like
any other failure, instead of being discovered when the transcript turns out to
have one voice in it.

Two consequences of the same fault are fixed with it. A device that changed
*during* a recording left a microphone track a few seconds long — the file's
format is fixed by its first buffer, and every later write was refused — so the
track now resamples into the format it was opened with and stays one continuous
recording. And the silence question was firing a minute into meetings where
somebody was talking the whole time: it only ever heard the system-audio track,
because the microphone side was never arriving.

Speaker attribution was collateral damage rather than a separate problem. "You"
is the microphone track and "Them" is everything else; with no microphone track
there was no "You" at all, and every voice in the room arrived through one
channel with nothing to separate them by.

`Griasa --mic-probe [seconds]` opens the microphone the way a recording does and
says what arrived — the question the app could not answer for itself.

**The site and the README describe the app that now exists** — the brief grouped
by why each promise is being shown, closure from evidence, the review of undated
promises, addresses and merging on a person's page, and the MCP endpoint, which
was not mentioned anywhere on the site at all. The screenshots are regenerated,
and can now be regenerated by anybody: `GRIASA_STORE` points every store at
another directory, so `Support/shoot-docs.sh` photographs an invented company
instead of somebody's real meetings.

## 1.0.10 — 2026-09-11

**The "who was on this call" question has a search box, and ticks what it can
work out for itself.** The roster grows past what fits in the list, and scrolling
for one name after every meeting is the kind of small friction that ends with the
question being skipped. It filters as you type, and a name you have already
ticked stays visible whatever you type — a tick you cannot see is a name on a
transcript that nobody chose.

It also looks at the calendar. If a meeting overlapped the recording, the people
on that invitation who are already on your list are ticked when the question
appears, with a line saying which meeting they came from, because boxes that tick
themselves without explanation are worse than boxes you tick by hand. Only people
already on the list: a large invitation carries a long tail of names that were
never worth remembering, and adding them would make the question harder to
answer, not easier.

The event is chosen by how much time it shares with the recording, not by how
near it starts, and an overlap under a minute does not count — back-to-back calls
are normal, and the meeting that ended as yours began would otherwise tick an
entirely different set of people. Without calendar access, or with no matching
event, the question is exactly what it always was.

## 1.0.9 — 2026-09-10

**Old promises with no date now get asked about.** Most promises never carry a
date, and an undated promise never surfaces by itself, which is why the list only
ever grows. Anything undated and
made over a month ago is now offered for review, oldest first, eight at a time:
still open, done, or it was never a commitment. Saying it is still open puts it
away for another month rather than for ever.

No model is involved. It is arithmetic on dates, so it is instant, works with no
provider and no network, and cannot be wrong about anything except the calendar.

**The brief before a meeting is now about that meeting.** It used to list every
open promise involving anybody on the call, globally, with one-to-one follow-ups
mixed into group meetings — for a call that happens every week, a list nobody
reads. Promises are now grouped by why you are being shown them: overdue,
promised in an earlier meeting with exactly these people, from a one-to-one with
somebody on this call, or with these people from somewhere else. A promise
involving nobody in the room is not shown at all, and each group is capped with a
link to the full list.

Two obvious ways to recognise a recurring meeting were ruled out by measurement
first. Titles do not repeat between recordings — they are typed after the call —
so a series cannot be identified by name. And matching participants loosely, at
60% overlap, collapses unrelated meetings into one large cluster, which would
make every meeting part of every other meeting's history. An exact participant
set does repeat, and it works on everything already recorded. Neither "one-to-one" nor "which series" is
stored on a promise — both follow from the meeting it came out of, so there is
nothing to migrate and nothing that can drift out of step.

**And promises can now close themselves — with your agreement.** The pass that
already reads finished meeting notes gets a second question: which of the open
promises does this conversation say are done? Each answer must come with the
sentence from the notes that says so, and that sentence is checked against the
notes word for word — evidence the model wrote itself would be the one thing that
makes a suggestion impossible to judge.

Nothing is closed automatically. A detection appears as "Looks done" with its
quote, and one button closes it while the other says it is still open. The errors
here are not symmetric: wrongly closing a promise means forgetting something you
owe and hearing about it from the person you owed it to, while wrongly leaving one
open costs a line of noise.

## 1.0.8 — 2026-09-08

**Starting a recording could abort the app.** It happened twice in a week, on
1.0.6 and again on 1.0.7, and the reason was one line: the microphone tap was
installed with the format the input node had cached. That value goes stale when
the audio device changes while nothing is recording — AirPods connecting is
enough — and AVFoundation then compares it against the live hardware and raises
an exception. Measured from the crash: the node was reporting 24000 Hz while the
hardware was at 48000. An exception from a C++ library cannot be caught in
Swift, so there was nothing to handle and the process aborted on the first click
of Start Recording.

No format is passed now, which means there is nothing to disagree with the
hardware. Nothing downstream changed: every consumer already took its format
from the buffer it was handed, and the accessor that exposed the stale value had
no callers at all — it is gone rather than corrected. A device that reports no
channels is now refused with an ordinary error instead of reaching the exception.

**One local speech server, not several.** An abort skips the shutdown path, so
the `whisper-server` subprocess survived it. The next launch has no handle to
that orphan and decides whether to start one from a health check with a
one-second timeout, which a server busy transcribing does not answer in time —
so a second was launched. Both then held the same port, and requests were split
between them. On this machine two were listening, one of them started 40 days
earlier and still carrying that day's vocabulary. Any leftover is now cleared at
launch, before the first request.

## 1.0.7 — 2026-09-02

**A person's addresses are visible and editable, and a person can be removed.**
The addresses were being learned silently from calendar invitations and shown
nowhere, so a wrong one could not be found and a right one could not be added by
hand — which mattered most for colleagues whose name transliterates differently
from the way they write it themselves. They now sit on the person's page, one
line each, with a field to add one and a button to forget one. A typed string
that is not shaped like an address is refused, because the matching rules fall
back to comparing the local part against a name, and a shapeless one becomes a
way to attach one colleague's meetings to another. An address already held by
somebody else is refused too, and says who has it.

**Two entries for one human can be merged.** This is the ordinary accident here:
the names are typed in a hurry the moment a call ends, so a second spelling makes
a second person. Merging moves their meetings, their promises, their addresses
and their roster entry onto the person you keep, and keeps the notes from both.
The dossier does not merge — the newer one is kept whole, because half of one
description followed by half of another would read as a single account of
somebody and be false.

Deleting is offered as well, underneath, and says what it leaves behind: the page
goes, the name leaves the list offered after a call, and any recorded meetings
and promises keep the name without a page behind it. That is why merging comes
first — reaching for delete to fix a duplicate is how the duplicate's half of the
history gets thrown away.

## 1.0.6 — 2026-09-02

**The silence question was dismissing itself with its own beep.** It appeared,
sounded the alert that is meant to reach you in another room, and vanished about
a second later — then came back a minute later and did it again, never on screen
long enough to click. The cause was measured rather than guessed: the alert
sound comes back in through the system-audio capture at -16.9 dBFS, 23 dB above
the level that counts as somebody talking, so the watch heard itself and
concluded the meeting had resumed. `excludesCurrentProcessAudio` does not help,
because macOS does not play the alert as this app's audio.

Sound now has to keep going for four seconds before it counts as a conversation
resuming. The longest alert sound macOS ships is 2.16 s, so no beep can clear
that bar — and neither can a notification chime, a cough or a door, all of which
used to cancel the question just as effectively. A recording is also no longer
stopped in the middle of a sound: if something is arriving as the countdown ends,
it gets another moment to turn into speech, because the one thing this feature
must never do is cut off a meeting that has started again.

Two smaller things found while measuring. "Keep recording" was marked as the
default action, but the panel is borderless and can never become the key window,
so Return reached nothing — the button keeps its emphasis and no longer promises
a key that does not work. And `Griasa --silence-probe` now exists: it plays the
beep, measures what each input hears, and reports whether the question survives.

**The welcome guide had been describing a different app.** It opened on
dictation, and promised three system permissions at a point where Griasa asks
for four — the calendar request that makes the brief work is asked at launch,
so a new user met a dialog the guide had not mentioned. It now leads with
recording a conversation and the promises that come out of it, lists the
calendar row alongside the other three with what declining costs, and says
where the MCP endpoint is and that it is off until you switch it on.

## 1.0.5 — 2026-08-31

**Griasa can be read by the AI assistant you already have open.** Switch on
*Settings → System → AI assistants (MCP)* and Claude Code, Codex, Cursor or
anything else speaking MCP can ask what was promised, by whom, what the last
conversation with somebody was about, and what the next meeting holds — without
opening Griasa.

Eight questions are answered: open promises split into yours and other people's,
one colleague with their notes and last conversation, meetings by search, one
meeting, one transcript, the next brief, people, projects. Reachable only from
this Mac and only with a token, which the settings screen will copy as a ready
client configuration.

Two things are worth knowing before you turn it on. Audio still never leaves your
machine — but whatever an assistant reads goes wherever that assistant sends its
context. That is why the summary of a meeting and the transcript of it are
separate questions: asking about commitments cannot pull months of conversation
into a cloud model by accident. And writes are not in this release at all; an
assistant can read and change nothing.

**The pre-meeting brief works for the other half of your team.** It was showing a
list of attendees and a Join button, with the last meeting and both promise lists
missing — and the reason was alphabet. Names stored in Cyrillic could never match
the Latin ones calendars send, so those colleagues were unrecognised, and every
part of the brief that needs a recognised person stayed empty.

Names are now transliterated before comparison, which catches the common cases,
and colleagues have addresses: an invitation's address is remembered against the
person it belongs to, so the next invitation is recognised by fact rather than by
comparing spellings. An attendee Griasa cannot place now offers *Who is this?* —
choose the colleague once, and every later invitation from that address is
certain.

Two smaller fixes fall out of the same work. An ambiguous name is no longer a
match: with two colleagues called Ivan the old code silently picked one and
attached meetings and promises to whoever happened to be first. And an attendee
who arrives with an address but no display name is shown rather than dropped.

## 1.0.4 — 2026-08-27

**The pre-meeting brief still never appeared, and 1.0.3 was wrong about why.**
That release added the calendar entitlement and said the permission you had
already granted would now be used. For "Remind me" and for `{slots}` that was
true. For the brief it was not, because nothing in the app had ever asked for
calendar access at all.

The request existed in exactly two places, both requiring you to act first: the
`{slots}` snippet, and the "Prep next meeting" menu item. The watcher that is
supposed to open the brief five minutes before a call checks the authorization
status on a timer and — deliberately, so that a background timer never throws a
dialog at somebody mid-sentence — never prompts. Nothing else asked. So the
feature was on by default and silently dead, and because macOS does not list an
app that has never requested a permission, it did not even appear under Privacy
& Security → Calendars for you to grant it by hand.

Griasa now asks for calendar access at launch, once, and only while the brief is
switched on. If access is refused, the Prep tab says so instead of showing
nothing. `release.sh` gained a check, beside the one that compares entitlements
against the source: a feature that runs on its own and is gated on a permission
must have a request on the launch path.

**A recording no longer runs all night.** A session left running overnight filled
the disk until macOS flagged the process for exceeding its write limit. Nothing
in the app had any opinion about a recording nobody was speaking into.

When neither the microphone nor the Mac's own audio has carried speech for a
while, a small window asks whether to carry on. "Keep recording" restarts the
clock, so the same wait asks again rather than never asking twice. With no answer
at all the recording stops by itself, gets transcribed exactly as a manual stop
would be, and the transcript ends with a line saying it stopped automatically and
after how long. Both intervals are in Settings → Meetings → Silence, and default
to five minutes and two. If speech resumes while the question is on screen, the
question disappears and the recording continues — losing a meeting that was in
progress would be the worst thing this feature could do, so it is the case with
the most tests behind it.

**Fixed a crash in the microphone path.** A crash report showed SIGSEGV with the
program counter at zero on CoreAudio's IO thread, which is not a null object
being read but CoreAudio calling a function pointer that no longer exists. The
tap was being removed before the engine was stopped, so a message already on its
way arrived after its block was freed; the engine was also being mutated from
whichever thread happened to call in, and AVAudioEngine is not thread-safe. Every
engine operation now happens in order on one queue, the engine stops before its
tap is removed, and a change of audio device — sleep and wake, AirPods
connecting, a dock — puts the microphone back instead of leaving the recording
silently dead.

**The window can be pinned.** The hub closed whenever you clicked into another
app, which is right for a popup and wrong for reading history or working through
commitments. The pin beside the tabs keeps it open, and remembers.

## 1.0.3 — 2026-08-13

**Calendar and Reminders work in the signed build.** They never have. Hardened
Runtime — required for notarization — refuses an EventKit call from a process
without the matching entitlement, *even after you have granted permission in
System Settings*, and this app shipped without them. So three advertised features
were dead in every release up to and including 1.0.2:

- **"Remind me" (⌃⌥⌘R)** could not create anything in the Reminders app.
- **`{slot}` and `{slots:3}`** could not read your calendar, so meeting proposals
  had no free time to offer.
- **The pre-meeting brief** never appeared, because the watcher could not see the
  next event.

All three worked in local development builds, which is exactly why it went
unnoticed: a local build has no Hardened Runtime, so nothing was refused. The
entitlements file even said in a comment that calendar and reminders access
needed no entitlement. It was wrong, and a comment cannot be tested.

If you granted Calendar or Reminders access to an earlier version and it did
nothing, that was this. Update, and the permission you already gave will be used.

## 1.0.2 — 2026-08-13

**A person's name can be corrected.** Names are typed in a hurry, in the question
that appears the moment a recording stops — so typos happen, and until now one was
permanent: nothing could change it, and the misspelling was offered again after the
next call. The pencil beside the name on a person's page now fixes it in the four
places a name is stored: the page, the participant list of every meeting they were
on, the owner of their promises, and the remembered roster. It is all four at once
because the only thing joining them is the name itself — rename in one and the page
loses its meetings while the old spelling comes back next week.

Recorded transcripts keep the original spelling. A transcript is a record of what
was said, and rewriting it would make the notes disagree with the audio they came
from. Renaming onto a name that already exists is refused rather than merged: two
people becoming one means deciding what happens to two sets of notes and two
dossiers, which is your decision, not the app's. Changing only case or spacing is
allowed, since that is the most common correction of all.

**The rules live typing must never break are now checked, not described.** `./test.sh`
replays recognizer hypotheses and fails if emitted text ever stops growing, if a
hypothesis that re-worded the start of an utterance extends its end, or if the
language leg stops holding. Two of those were regressions that actually shipped in
earlier builds. `release.sh` runs the checks before it will build anything, so a
broken invariant costs a second instead of two notarization round trips — this is
the first release that had to pass them.

## 1.0.1 — 2026-08-11

**Meeting notes read as notes.** The detail pane was printing its own source —
`## Summary` and `**Dana**` instead of a heading and a name. Headings, bullets,
quotes and emphasis now render. Copy and Export still hand over the Markdown,
which is what Notion, Obsidian and git want.

**The history list is scannable again.** Every meeting's preview line read
"## Summary", so the column you scan by said the same thing on every row. It now
shows the first line that carries content. History also opens on your newest
entry instead of an empty pane asking you to click first.

**The transcript mirror folder no longer defaults to somebody else's directory.**
1.0 shipped with `~/work/wispr/transcripts` as the default — the author's own
path, under the project's former name. The setting is now *Transcript mirror
folder* (Settings → Folders) and is **empty by default**: copying your meeting
notes to a second location should be something you ask for. If you set your own
path, it is untouched.

**New: `--open <tab>` and `--shoot <path>`.** `Griasa --open commitments` opens
that tab directly; `--shoot out.png --size 1280x880` saves a picture of it and
quits. For documentation, and for saying which screen you mean.

## 1.0 — 2026-08-10

First public release. [Download](https://github.com/Stari-am/griasa/releases/latest) —
signed with a Developer ID, notarized by Apple, universal (Apple silicon and Intel).

**Dictation.** Hold a key and talk; the words appear in whatever app has focus,
while you are still speaking, and are replaced once by a polished version on
release. Speech recognition is local — Apple's recognizer or `whisper.cpp`
(large-v3-turbo, installed on first launch). Two or three languages run as
parallel recognition legs and the winner is locked in for the utterance.

**Meetings.** Records the microphone and everything the Mac plays, together, into
timestamped session folders, and produces a Markdown transcript with speakers,
summary and your own live notes woven in.

**Follow-through.** Promises made on a call are extracted automatically — who
took what on and by when — split into yours and other people's, exportable to
Apple Reminders or as tasks Todoist, Things and Linear can split into rows.
A page per colleague, built from the meeting roster. A brief a few minutes before
each calendar event, without stealing keyboard focus.

**Capture, anywhere.** Select text or drag a rectangle over the screen and turn it
into a reminder, plain text via OCR, or a reply drafted from the visible thread.

**Snippets.** Typed abbreviations that expand in place with live values —
genuinely free calendar slots, your open commitments, clipboard contents, or the
answer to a question asked inline with `;ai … ;;`.

**Your choice of AI.** Anthropic, OpenAI, Gemini, any OpenAI-compatible endpoint
including Ollama, or the `claude` / `codex` CLI you already pay for — no API key
in that last case. With Ollama plus local Whisper, nothing leaves the Mac at all.

**Requires** macOS 14 or later. Homebrew only if you want the local Whisper
engine; without it the app says so and keeps working on Apple's recognizer.
