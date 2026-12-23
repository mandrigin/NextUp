#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -swift-version 6 -o build/nextup-tests NextUp/Google/*.swift NextUp/Models.swift NextUp/Views/DockFace.swift NextUp/Support/{RelativeTime,Glance,AgendaWeek,OverlapLayout,DockState,LiveMeeting,HiddenMeetings,MotionDetector,VibrationWake,AgendaCache,PrivateFile,LockAudio,PowerKeeper,MeetingLink,CallPlanner,AIConversation,SchedulerCLI,SchedulerChat}.swift Tests/main.swift Tests/SchedulerChecks.swift Tests/InvitationChecks.swift
build/nextup-tests
swiftc -swift-version 6 -o build/guard-tests NextUp/Support/GuardConfirmation.swift Tests/Guard/main.swift
build/guard-tests
