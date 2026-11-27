# Leadership Pathway

An iOS app (SwiftUI) for following a **34-week Bible reading plan** and tracking your progress through it.

## The study plan

The plan comes from the original schedule image ([`docs/source-reading-plan.jpg`](docs/source-reading-plan.jpg)). It's transcribed in [`tools/plan_source.txt`](tools/plan_source.txt) and published as:

- [`docs/STUDY_PLAN.md`](docs/STUDY_PLAN.md): the full plan as readable tables
- [`LeadershipPathway/Resources/reading_plan.json`](LeadershipPathway/Resources/reading_plan.json): the structured data the app loads

**Structure:** 34 weeks × 5 reading days = 170 sessions (339 passages). Three tracks run in parallel through the plan:

| Track | Coverage |
| --- | --- |
| New Testament | Mark → Acts → Romans → Luke → 1–2 Cor → Gal → Eph → Phil → Col → Matthew → Hebrews → James → John → 1–2 Thess → 1–2 Tim → Titus → Philemon → 1–2 Pet → 1–3 John → Jude → Revelation |
| Psalms | 1–150, in order |
| Proverbs | 1–31, in order |

Days 1, 3 and 5 usually pair the New Testament reading with Psalms. Days 2 and 4 pair it with Proverbs.

To change the plan, edit `tools/plan_source.txt` and regenerate. The script validates that there are 34 weeks of 5 days each and that every book name is recognised:

```sh
python3 tools/build_plan.py
```

## The app

| Tab | What it does |
| --- | --- |
| **Today** | Progress ring and streak, on-track status against the course calendar, this week's **memory work** card with today's practice step and audio, the next reading day, and the course week (Knowing God chapter, meeting night). |
| **Plan** | All 34 weeks with per-week progress. Open a week to see its days; swipe a day to mark it read or unread. |
| **Group** | Start a reading group or join one through an invite link. Members see who has read today, days completed and on-track status; share reflections; the leader posts a weekly discussion question and can nudge members. |
| **Progress** | Days, weeks, passages and streak; progress for each track; a 34 × 5 heatmap of the whole plan. |
| **Settings** | Course schedule, daily reminder, progress reset, ESV notice. |

### Course calendar and memory work

`LeadershipPathway/Resources/course.json` holds the Sovereign Grace Church Leadership Group plan (Oct 21, 2026 – Jun 23, 2027): each week's Wednesday due date, Thursday meetings, Knowing God chapter and memory work (Colossians 3:1–17, then the Nicene Creed). Course week *N* covers plan week *N*. "On track" means every week whose due date has passed is read in full. For a new course, replace `course.json`.

Memory practice steps up through the week: read, first letters, gaps, mostly hidden, then a typed or dictated test with a score.

### ESV text and audio

Reading text, memory text and audio come from Crossway's [ESV API](https://api.esv.org). Put the API key in `LeadershipPathway/Resources/ESVKey.txt` (one line). The file is git-ignored; without it the app still runs and passages open in the Bible app instead. Memory verses are cached on the device; reading text and audio are streamed, within Crossway's storage limits. Bible-app links use bible.com (ESV, version 59), which open YouVersion when installed. The Nicene Creed is read aloud with the system voice.

### Groups (iCloud)

Groups use CloudKit sharing in the container `iCloud.com.miguelserna.leadershippathway`. A group is a record zone in the leader's private database, shared as a whole zone through a public read/write link; members reach it through their shared database. Group data counts against the leader's iCloud storage (a few hundred KB a year), so the app costs users nothing. Debug builds on a real device create one record of every type once, so the schema can be deployed to Production from the CloudKit Console after model changes.

### Requirements

- Xcode 16 or later
- iOS 17 or later (iPhone and iPad)

### Running

1. Open `LeadershipPathway.xcodeproj` in Xcode.
2. Select the **LeadershipPathway** scheme and an iPhone simulator, then press ⌘R.
3. The project is signed with the team `LTA88BWZS2` and bundle ID `com.miguelserna.leadershippathway`.
4. Run the unit tests with ⌘U.

The project uses Xcode's synchronized folders, so new files added under `LeadershipPathway/` or `LeadershipPathwayTests/` are picked up automatically.

### Layout

```
LeadershipPathway/
  LeadershipPathwayApp.swift   App entry point
  Models/ReadingPlan.swift     Plan model and JSON loading
  Stores/ProgressStore.swift   Progress, streaks, schedule status, persistence
  Services/ReminderScheduler.swift
  Views/                       Today, Plan, Day detail, Progress, Settings
  Resources/reading_plan.json  Generated plan data
LeadershipPathwayTests/        Unit tests for the plan data and progress logic
tools/                         Plan transcription and generator script
docs/STUDY_PLAN.md             Generated human-readable plan
```
