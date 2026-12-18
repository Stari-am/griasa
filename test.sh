#!/bin/zsh
# Runs the invariant checks. Compiles with swiftc directly, like build.sh, so it
# works on a machine with only the Command Line Tools and needs no test
# framework — the point is that a broken rule fails a command, not that there is
# a test target.
#
# release.sh runs this first and refuses to build if it fails.
set -e
cd "$(dirname "$0")"

BIN="${TMPDIR:-/tmp}/griasa-checks"

# Only the units under test, plus whatever they need. PartialStabilizer imports
# nothing but Foundation, which is what makes it testable in isolation.
swiftc -O \
  Sources/Griasa/PartialStabilizer.swift \
  Sources/Griasa/SilenceLevel.swift \
  Sources/Griasa/PersonIdentity.swift \
  Sources/Griasa/MeetingPeople.swift \
  Sources/Griasa/MicChoice.swift \
  Sources/Griasa/CommitmentModel.swift \
  Sources/Griasa/CommitmentScope.swift \
  Sources/Griasa/MeetingAttendance.swift \
  Sources/Griasa/AudioFormatMatch.swift \
  Sources/Griasa/TranscriptCleaner.swift \
  Sources/Griasa/ProviderDefault.swift \
  Sources/Griasa/SecretMigration.swift \
  Sources/Griasa/ModelManifest.swift \
  Sources/Griasa/ManagedPolicy.swift \
  Sources/Griasa/RecordingNotice.swift \
  Sources/Griasa/RecordingHousekeeping.swift \
  Sources/Griasa/ImportedNotes.swift \
  Sources/Griasa/GranolaImport.swift \
  Sources/Griasa/GranolaClient.swift \
  Sources/Griasa/CLIFlags.swift \
  Sources/Griasa/FirstRunPlacement.swift \
  Sources/Griasa/LocalModelCatalog.swift \
  Sources/Griasa/LocalRouting.swift \
  Sources/Griasa/LocalRuntimeParsing.swift \
  Sources/Griasa/LocalEngineChoice.swift \
  Sources/Griasa/LocalSetupMemory.swift \
  Sources/Griasa/OllamaRequest.swift \
  Sources/Griasa/LlamaStream.swift \
  Sources/Griasa/LocalFailure.swift \
  Sources/Griasa/LlamaServerRules.swift \
  Sources/Griasa/PendingSummaries.swift \
  Sources/Griasa/MCPProtocol.swift \
  Sources/Griasa/MCPEndpoint.swift \
  Sources/Griasa/MCPPrompts.swift \
  Sources/Griasa/MCPBundle.swift \
  Sources/Griasa/DownloadResume.swift \
  Sources/Griasa/TranscriptChunker.swift \
  Sources/Griasa/TranscriptAssembler.swift \
  Sources/Griasa/QuoteMatch.swift \
  Sources/Griasa/LongMeetingMap.swift \
  Sources/Griasa/PromiseOwner.swift \
  Sources/Griasa/FollowUp.swift \
  Sources/Griasa/ContextBudget.swift \
  Sources/Griasa/WordSearch.swift \
  Sources/Griasa/DecisionModel.swift \
  Sources/Griasa/TeamDigest.swift \
  Sources/Griasa/DailyBrief.swift \
  Sources/Griasa/WidgetSnapshot.swift \
  Sources/Griasa/PhoneInbox.swift \
  Sources/Griasa/ReminderSync.swift \
  Sources/Griasa/WhatsNew.swift \
  Sources/Griasa/UpdateRules.swift \
  Sources/Griasa/SearchChunks.swift \
  Sources/Griasa/HybridRank.swift \
  Sources/Griasa/SearchVectors.swift \
  Sources/Griasa/SearchIndex.swift \
  Sources/Griasa/CapturedPromise.swift \
  Sources/Griasa/DueDate.swift \
  Sources/Griasa/BenchmarkScore.swift \
  Sources/Griasa/LanguageGuess.swift \
  Sources/Griasa/MeetingLanguage.swift \
  Sources/Griasa/Prompts.swift \
  Sources/Griasa/GrammarPrompt.swift \
  Sources/Griasa/StoreRoot.swift \
  Sources/Griasa/ConversationStore.swift \
  Sources/Griasa/TelegramExport.swift \
  Sources/Griasa/ConversationIngest.swift \
  Sources/Griasa/ChatIdentity.swift \
  Sources/Griasa/ChatDayText.swift \
  Sources/Griasa/ConversationModelGate.swift \
  Sources/Griasa/ConversationImportRules.swift \
  Sources/Griasa/AssistantWrites.swift \
  Sources/Griasa/IngestHTTP.swift \
  Sources/Griasa/ConversationRetention.swift \
  Sources/Griasa/MeetingTemplates.swift \
  Sources/Griasa/MeetingTemplateStore.swift \
  Sources/Griasa/SinceLastTime.swift \
  Sources/Griasa/NotesSplice.swift \
  Tests/StabilizerChecks.swift \
  Tests/CLIFlagsChecks.swift \
  Tests/SilenceChecks.swift \
  Tests/IdentityChecks.swift \
  Tests/MCPChecks.swift \
  Tests/MCPEndpointChecks.swift \
  Tests/ScopeChecks.swift \
  Tests/CommitmentChecks.swift \
  Tests/AttendanceChecks.swift \
  Tests/AudioFormatChecks.swift \
  Tests/CleanerChecks.swift \
  Tests/ProviderDefaultChecks.swift \
  Tests/SecretChecks.swift \
  Tests/ModelChecks.swift \
  Tests/ManagedChecks.swift \
  Tests/NoticeChecks.swift \
  Tests/RecordingRulesChecks.swift \
  Tests/ImportChecks.swift \
  Tests/GranolaChecks.swift \
  Tests/GranolaClientChecks.swift \
  Tests/FirstRunChecks.swift \
  Tests/LocalModelChecks.swift \
  Tests/RoutingChecks.swift \
  Tests/RuntimeParsingChecks.swift \
  Tests/EngineChoiceChecks.swift \
  Tests/OllamaRequestChecks.swift \
  Tests/PendingChecks.swift \
  Tests/SetupMemoryChecks.swift \
  Tests/LlamaStreamChecks.swift \
  Tests/LlamaServerChecks.swift \
  Tests/ResumeChecks.swift \
  Tests/LongMeetingChecks.swift \
  Tests/BenchmarkChecks.swift \
  Tests/GrammarChecks.swift \
  Tests/ConversationChecks.swift \
  Tests/WordSearchChecks.swift \
  Tests/HybridSearchChecks.swift \
  Tests/DecisionChecks.swift \
  Tests/DailyBriefChecks.swift \
  Tests/PhoneCaptureChecks.swift \
  Tests/SearchIndexChecks.swift \
  Tests/TemplateChecks.swift \
  Tests/SinceLastTimeChecks.swift \
  Tests/NotesSpliceChecks.swift \
  Tests/main.swift \
  -o "$BIN"

"$BIN"
