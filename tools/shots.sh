#!/bin/zsh
# Screens and states of design v3, shot in the booted simulator:
#   tools/shots.sh [light|dark] [name ...]
# Each shot is the app launched with -demo 1 (the example day, no network)
# and its launch arguments (Shell in
# App/Design/Shell.swift reads them), saved to docs/design/shots/.
set -e
cd "${0:A:h}/.."
mode=${1:-light}; shift || true
app=build/dd/Build/Products/Debug-iphonesimulator/LifeOS.app
out=docs/design/shots
xcrun simctl install booted $app
xcrun simctl ui booted appearance $mode
xcrun simctl status_bar booted override --time 9:41 --batteryLevel 100 --cellularBars 4 --wifiBars 3
typeset -A shots
shots=(
  today         "-tab today -hour 14"
  today-ani     "-tab today -hour 14 -wants 1"
  today-empty   "-tab today -load empty -hour 8"
  today-loading "-tab today -load loading"
  today-offline "-tab today -load offline -hour 14"
  fan           "-tab today -fan 1"
  habits        "-tab today -habits 1"
  sections      "-tab sections"
  tasks         "-place tasks"
  goals         "-place goals"
  goal-new      "-place goals -goalnew 1"
  projects      "-place projects"
  learning      "-place learning"
  github        "-place github"
  travel        "-place travel"
  trip-new      "-place travel -tripnew 1"
  freelance     "-place freelance"
  freelance-entry "-place freelance -entry 1"
  medical       "-place medical"
  medical-new   "-place medical -medicalnew 1"
  notes         "-place notes"
  settings      "-place settings"
  note          "-place notes -note 1"
  note-new      "-place notes -note 1 -new 1"
  food          "-tab food -hour 14"
  food-plan     "-tab food -plan 1 -hour 15"
  food-plan-edit "-tab food -plan 1 -planedit 1"
  food-empty    "-tab food -load empty -hour 8"
  food-goals    "-tab food -foodgoals 1"
  body          "-tab body -wants 0"
  body-ani      "-tab body -wants 1"
  steps-goal    "-tab body -stepsgoal 1"
  workout       "-tab body -workout 1"
  workout-add   "-tab body -workout 1 -addexercise 1"
  routine       "-tab body -bodypart 1 -routine 1"
  money         "-tab money"
  money-accounts "-tab money -part 2"
  money-empty-open "-tab money -part 2 -empty 1"
  money-transfer "-tab money -part 2 -transfer 1"
  money-budgets "-tab money -part 3"
  money-row     "-tab money -txedit 1"
  food-meal     "-tab food -meal 1"
  sheet-empty   "-tab today -sheet empty"
  sheet-parsed  "-tab today -sheet parsed"
  sheet-food    "-tab food -sheet empty -kind food -hour 21"
  sheet-error   "-tab today -sheet error -kind set"
  sheet-saved   "-tab today -sheet saved"
  ani           "-tab today -ani 1"
  ani-level     "-tab today -ani 1 -levelsheet 1"
  signin        "-signedout 1"
  signin-failed "-signedout 1 -loginfailed 1"
)
names=(${@:-${(k)shots}})
for name in $names; do
  xcrun simctl terminate booted me.tarassov.lifeos 2>/dev/null || true
  xcrun simctl launch booted me.tarassov.lifeos -demo 1 ${=shots[$name]} >/dev/null
  sleep ${WAIT:-2.5}
  xcrun simctl io booted screenshot --type=png $out/$name-$mode.png 2>/dev/null
  echo $out/$name-$mode.png
done
