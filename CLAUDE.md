# Claude Code in this repository

The iOS client of Life OS. Its server is life-os-cpp, checked out beside this
repository (`../life-os-cpp`), and the two are developed together.

## Client and server together

- When a screen needs a route, a field or a fix the server does not have, the
  server change is part of the same task: a branch and a PR in life-os-cpp,
  made by the rules of its own `CLAUDE.md` (branch from `master`, changelog
  fragment, `docs/openapi.yaml` and `src/api/Endpoints.hpp`, its gates, C++
  only built in its CI). Do not leave the gap only as a note in
  `docs/design/handoff.md`; the note there says what the PR is.
- The client is written against the contract of that PR. Where the server is
  not live yet, the client keeps working on the server that is (hide the new
  part when the route answers 404, as with `food/plan`).
- The owner merges and deploys the server. Never deploy to the cluster, never
  tag a release. After the owner says it is deployed, check the client against
  production (`https://life-os.tarassov.me/api/v1/`).
- Never touch the uncommitted `deploy/values-prod.yaml` in life-os-cpp.

## Contract check

`tools/check-api.py` finds every route the app calls in life-os-cpp's
`docs/openapi.yaml` (the working tree of `../life-os-cpp`, or `LIFE_OS_CPP`)
and fails on one the spec lacks. Run it before a commit that changes a call,
with the server checkout on `origin/master` or on the server branch of the
task. It checks paths and methods, not fields.

## Building and testing

```
xcodegen generate -q
xcodebuild -project LifeOS.xcodeproj -scheme LifeOS \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath build/dd test
```

Screens: `tools/shots.sh light <name>` into `docs/design/shots/`.

## Commits

Plain commit messages, no AI attribution lines. There is no remote for this
repository.
