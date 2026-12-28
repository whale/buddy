# Sending Buddy for iPhone to TestFlight

`.github/workflows/testflight.yml` builds the app on GitHub's Mac, signs it, sends it to TestFlight and waits until Apple shows it there. **It hasn't sent a version of Buddy yet.** Take this sentence out once it has. The same job has sent another app of Whale's, so the way itself works.

## Send a version
A chat does this when Whale asks. Whale runs nothing and needs no Mac:

`gh workflow run testflight.yml --repo whale/buddy --ref main -f branch=<branch to send>`

It is also on GitHub, under **Actions › TestFlight › Run workflow**. It never starts by itself. The run ends with one sentence that says whether the version is on TestFlight. On the iPhone, Whale opens TestFlight and presses Update.

Before it: `RELEASE-CHECKLIST.md`, and `MARKETING_VERSION` in `ios/project.yml` the same as the Mac version (`AGENTS.md`, rule 5).

## Who gets it
The internal testing group in App Store Connect. Apple lets only [people with a login to Whale's Apple account](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers) be in one; the job itself can't see who they are. **Friends in an external group don't get a version from this job.** At the end it asks Apple about that, and warns when the answer is anything else. Friends stay on the version they have until one is sent to them on purpose. Today only the old way does that: `pnpm ios:beta`, from a Mac with Xcode signed in, and only when Whale asks for it. (With `BETA_INTERNAL_ONLY=1` that one is for Whale alone too.) Never run the two at the same time: the old way tells friends about Apple's newest version, and that could then be this job's.

**The "Update ready" card in the app** (`AppUpdate.swift`) reads `ios-latest.json`. This job doesn't touch that file, because the card would send friends to a version they can't get. So the card doesn't announce these versions, not even on Whale's iPhone. TestFlight itself does. The card keeps working for versions that friends get, also on an iPhone with a version from this job, because the numbers stay whole and only go up.

## The number
Every build's number is the day and time it was started, as one whole number: 2612271840 is 27 December 2026, 18:40 UTC. That is higher than every earlier build, and the old way still works after it, because that adds 1 to the latest number.

## Setup
Done on 2026-12-27, says the chat on Whale's Mac that did it. A chat there does it again once a year (the certificate and the profiles last that long), or when a run says that something is missing. In a checkout of Whale's keyboard project, whose `docs/TESTFLIGHT.md` has the details:

`~/.claude/scripts/with-keys node .github/testflight-setup.mjs whale/buddy fyi.whale.buddy`

The Mac only because the Apple key is there: nothing is built on it.

## When it stops
| It says | What helps |
|---|---|
| nothing, and every job was skipped | it was started from another branch than `main`: start it with `--ref main` |
| nothing, and a job ends after 15 minutes with "not acquired by Runner" | GitHub had no Mac free: start it again later |
| Xcode 26.6 isn't there (`DEVELOPER_DIR`) | GitHub's `macos-latest` moved on: see "Xcode 26 builds it" below |
| secrets are missing, or there is no profile | run the setup again |
| the app couldn't be signed, and the lines above name the certificate or a profile | run the setup again: they may have ended, or the app has a new ability the profile doesn't know |
| it isn't allowed to do everything any more now that it's signed | the profile lacks an ability the app has: turn it on for the bundle ID at Apple, then run the setup again |
| no privacy list | merge `main` into the branch first |
| Apple doesn't know this key | the key was taken back: run the setup with `--replace-key` |
| a required agreement is missing | the Account Holder accepts it in App Store Connect › Business |
| a piece of the app didn't arrive | start a new run |

## Good to know
- **It can send only this app:** `fyi.whale.buddy`. Anything else stops before it's signed.
- **The key and the certificate are only on machines that never run the branch's own code.** Anyone who can push to this repository can still change the workflow on their branch and reach them, so give nobody else write access. That the workflow runs only from `main` stops accidents, not them.
- **Cost:** nothing. GitHub's Macs are free for public repositories.
- **Xcode 26 builds it, until April 2027.** [From then on Apple takes only Xcode 27 or later](https://developer.apple.com/app-store/submitting/). Before that month, change `runs-on` and `DEVELOPER_DIR` in the workflow, both twice, to a Mac with Xcode 27, and look at Buddy on an iPhone and an iPad first: apps built with 27 have to [cope with changing window sizes](https://developer.apple.com/documentation/technotes/tn3192-migrating-your-app-from-the-deprecated-uirequiresfullscreen-key).
- **Which Mac:** `macos-latest`. On 2026-12-27 this public repository waited seven times for `macos-26` and got none, while `macos-latest`, the same machine and the same Xcode, came in 2 seconds. GitHub is [short of Macs](https://github.com/orgs/community/discussions/211885) until early 2027. If this one stops coming too, `macos-26-intel` came just as fast that day and is free as well.
- **`cloud`**, the other choice for signing, is only for when the certificate can't be used. It needs an Apple key with Admin access.
- **Buddy Cloud goes in while it's built**, from the secrets `BUDDY_CLOUD_URL` and `BUDDY_CLOUD_ANON_KEY` that the Mac app uses too. Without them it stops, because sync would stop on the iPhone. They aren't keys to keep: every copy of Buddy has them inside.
- **This repository is public**, so for a day anyone with a GitHub account can download the built app from the run. It has no key inside, and an iPhone doesn't install it from there.
- The scripts are the same in all of Whale's iPhone apps, except for "This app" at the top of `.github/testflight.sh`. Fix something in one, and copy it to the others.
