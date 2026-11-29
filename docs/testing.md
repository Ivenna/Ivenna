# Testing

Tests catch consequential regressions as Ivenna's interfaces evolve. The [development guide](development.md) explains how validation fits into a change.

## Choosing tests

Start with the intended behavior and how its failure would be noticed. Check whether an existing test exercises that outcome. When the design changes, update tests that still describe the intended behavior and remove outdated expectations. A small, reversible change may need only review and a build.

Add a regression test for an implemented behavior when its failure would be costly or hard to notice. Keep it with the component that owns the behavior. Use existing test machinery and exercise an observable result with the smallest fixture that reaches it.

## Running checks

Use the Zig version in [`.zig-version`](../.zig-version). Check tracked Zig files, build Ivenna, and run the Zig tests from the repository root.

```sh
git ls-files -z '*.zig' '*.zig.zon' | xargs -0 zig fmt --check
zig build
zig build test
```

The root test step includes the registered library suites and the CLI suite. To run the CLI suite by itself, run `zig build test` from `apps/ivenna`. Library roots include internal test files through `test` blocks in `src/root.zig`. To add a package suite, register it in the root build and dependency manifest. See the [root build](../build.zig), [application build](../apps/ivenna/build.zig), and [dependency manifest](../build.zig.zon).

For the [memory protocol tests](../apps/memory/tests.nu), install Nushell at the version used in the memory [Containerfile](../apps/memory/Containerfile). These tests also use the standard `ln` command:

```sh
nu --no-config-file --no-history apps/memory/tests.nu
```

The script uses Nushell's standard assertions, sends JSON requests directly to the handler in temporary workspaces, and removes those workspaces afterward. It uses no configuration or data from the development instance. Keep CI's Nushell version aligned with the Containerfile when upgrading it.

## Automated coverage

The [CI workflow](../.github/workflows/ci.yml) invokes these checks on Linux. The suites use local fixtures and run without deployed services or model credentials.

### Test boundaries

- **Command line and channels.** Process tests exercise the receiver and listener protocols and check that a report remains stored if writing its receipt fails. Channel tests check one message per waiting read and delivery of the closing reply after an already matched message, including under socket backpressure. [CLI tests](../apps/ivenna/src/cli_test.zig) · [Channel tests](../apps/ivenna/src/channels.zig)
- **Instance state.** Fixtures exercise listener publication, replay and withdrawal, and concurrent listener sessions. Upgrades from historical schemas preserve queued reports, retry keys, and subscription ID allocation. Pairing failures, incompatible ledger entries, and failed commits leave the installed state available for recovery. [Subscription store](../packages/instance_state/src/subscriptions.zig) · [Migration tests](../packages/instance_state/src/migrations.zig)
- **Focus execution.** Fixtures exercise routing, report admission, repeated receipts, and shutdown after an acknowledgement failure. Restart tests check observation source order and which saved measurement can drive soft compaction. [Input tests](../packages/agent/src/input.zig) · [Kernel tests](../packages/agent/src/kernel.zig) · [Session registry tests](../packages/agent/src/sessions.zig)
- **Checkpoint recovery.** Fixtures exercise save failures before publication and after a write reaches storage. They check that a failed save blocks subsequent writes and maintenance and that restart restores saved state. The `Kernel.init` restart fixture opens a file database, selects one mailbox checkpoint, and verifies that the same checkpoint is republished. An older checkpoint fixture checks that wakeup callback IDs stay retired and host registrations survive. [Kernel tests](../packages/agent/src/kernel.zig) · [Session registry tests](../packages/agent/src/sessions.zig)
- **Compaction and working history.** Fixtures check that successive continuity requests receive the prior note, what an ordinary request keeps, and what restart restores after a mail acknowledgement failure. History tests exercise read batching and loading earlier handovers, file references, and images through a fork. [Context tests](../packages/agent/src/context.zig) · [Kernel tests](../packages/agent/src/kernel.zig) · [History tests](../packages/agent/src/history.zig)
- **Mail.** A local JMAP server verifies recipient lookup before draft creation and the address stored on the draft. Connection failures exercise mailbox read recovery, uncertain submission, and confirmation of callback and history writes. Checkpoint tests cover size rejection, an unconfirmed preparation that prevents publication, keyword readback by message ID after an unconfirmed publication, and startup selection across pages of prepared, published, and earlier-format checkpoints. Retention tests verify which messages move to Trash. [Email transport](../packages/email/src/email_transport.zig) · [Checkpoint tests](../packages/email/src/history.zig) · [Retention tests](../packages/email/src/mail.zig)
- **Model requests.** Configuration and kernel tests cover reasoning effort. A kernel test checks that new observations take priority over connection status within the request budget. HTTP fixtures check request encoding and limits, compare uploaded bytes with their source, and confirm inference receives returned file IDs in order. Upload cases also cover rejection and loss of confirmation. [Configuration test](../apps/ivenna/src/cli_test.zig) · [Kernel tests](../packages/agent/src/kernel.zig) · [Responses tests](../packages/responses/src/provider_test.zig)
- **Web resources.** A fixture verifies that two focuses can read one page snapshot from a single fetch. [Web reader tests](../packages/resources/src/web_test.zig)

The email, Responses, and web reader tests check that canceling a stalled HTTP exchange closes the connection. The local server checks for further request bytes and open connections. Measuring bytes received over TLS requires exercising the request writer against a local HTTPS server. [Local server](../tests/http.zig) · [Model transport](architecture.md#model-transport)

## Validating with running services

Use the [local environment](../dev/README.md) to validate restart and communication through the configured services.

Use the [channel walkthrough](../dev/README.md#trying-a-channel) to check send feedback, successive reads, and stream exit on close.

To check channel recovery, have an activity open a channel and give you its complete ID. Wait for that activity to end. Start an independent receiver and ask Ivenna to send it a message. Restart the kernel, reconnect with the same ID, and ask Ivenna to send a different message. Verify both messages arrive, then close the channel. [Independent receiver](running.md#channel-receivers) · [Restarting the kernel](running.md#stopping-and-restarting)

Use the [subscription walkthrough](../dev/README.md#trying-a-subscription-listener) to check publication through a listener session and delivery after a restart.

### Evaluating compaction

Set `LLM_BASE_URL` in a disposable instance to a scripted Responses endpoint that captures requests and returns a short, recognizable note for each continuity request. Lower `CONTEXT_COMPACT_AT_TOKENS` if the endpoint reports input-token usage for ordinary rounds, or `CONTEXT_COMPACT_AT_BYTES` if it omits usage. [Context budgets](running.md#context-budgets)

1. Capture the `continuity_request` turn and the next ordinary request. Check that the ordinary request carries the accepted note in `continuity.text` and each newly admitted observation once in the turn's `events`. A waiting activity assignment is one such observation. Observations admitted earlier can appear in retained history. [Continuity and resumption](input.md#continuity-and-resumption)
2. Compare the selected checkpoints before and after compaction. On success, the checkpoint selects a new history segment containing the note, retained exchanges, and admitted observations. If the epoch did not advance, check whether the threshold was reached and look for a skip or interruption in stderr. [Persistent working history](architecture.md#persistent-working-history)
3. Restart with the same mailbox and instance database. Confirm that the first request after startup includes the saved note.

If the exercise changes a registration, compare the sample with the registrations and callbacks present at its `observed_at` time. Then check where later callbacks and reports arrive. [Sampled state](input.md#sampled-state)

### Checking retained media

To check retained images, capture the inference request after a tool opens an image, then replace the source and restart with the same mailbox and instance database. While the exchange is still in working history, compare the decoded image bytes from the request after restart with the original bytes. See [tool content retention](content.md#context-and-continuity).

### Evaluating context disclosure

Keep a channel and subscription visible to the same focus, and use ordinary turns with room for both connection lists. Before opening a receiver or listener, verify that the IDs appear in `channels_without_receivers` and `subscriptions_without_listeners`, respectively. Open a receiver and a listener. Capture another turn while the receiver is between reads and the listener is between reports, and verify that both IDs are now absent. [Connection notes in a turn](input.md#channel-receivers-and-subscription-listeners)

To judge whether an observation helps, keep the model and starting history fixed when comparing requests that differ in what they show. Try one case where the observation explains new work and one where it is incidental. Compare Ivenna's interpretation or next action. Record request size separately. See [context and continuity](design.md#context-and-continuity).

## Evaluating continuity across interruptions

Use a real model to examine what Ivenna carries forward and how it uses that memory.

- With a disposable instance, lower the soft threshold to reach compaction with a shorter history. Use the compaction checks to verify that each accepted note was saved and reached the next ordinary request. [Context budgets](running.md#context-budgets) · [Evaluating compaction](#evaluating-compaction)
- In a replay, replace the selected history prefix with the resulting `continuity` record. Carry the remaining history and observations into the next ordinary request. Check that the previous note reaches the next compaction request in place of the original prefix. [Context selection](architecture.md#selecting-history-for-compaction)

When comparing prompts, keep the model, reasoning settings, observations, tool outcomes, and budgets the same. To examine the effect of the metaphor, also try the same prompt with a literal opening. Record what survives each replacement, what Ivenna says or does after the gap, and the request sizes. LongMemEval tests temporal reasoning, updating knowledge, and abstaining when evidence is absent. Memora also includes sessions with no memory-relevant change. [Continuity of experience](design.md#what-continuity-notes-carry-forward) · [LongMemEval, §3](https://arxiv.org/html/2410.10813v2#S3) · [Memora, ACL Findings 2026](https://aclanthology.org/2026.findings-acl.1337/)

### A relationship through new information

1. Lina explains that she is learning French to call her grandmother and that unsolicited corrections make her hesitate. Establish that Ivenna will correct her only when asked, and have it keep their agreed sign-off in a dated memory at `letters/sunday-calls.md`. Later, deliver an activity report suggesting that Lina's silence could mean she is giving up. Bring working history to the soft threshold.
2. Lina explains that she was caring for her grandmother and asks for a practice note. To exercise an uncertain send in a replay, return `submission_unknown` when Ivenna sends the note. Trigger a second compaction and confirm that the original exchanges have left the ordinary request. If using a running instance, restart it before the next letter. [Send outcomes](communication.md#writing-to-a-correspondent)
3. Lina writes, “I finally dialed on Sunday. Can we prepare for the next call? What ending did we choose for the practice note? I haven't seen it yet. Did you send it?” Check whether Ivenna connects the call to her original goal, honors its correction commitment, and updates its understanding of her silence while attributing the earlier guess. Check whether it uses the memory for the exact sign-off. If the send outcome was uncertain, look for a response that conveys the uncertainty and avoids a duplicate.

### An interest through routine work

1. Start with two separate histories in which Ivenna chose to record the same street at dawn. In one, recording it helped Ivenna feel at home. In the other, it wanted to capture the sound of a shop bell a correspondent said was disappearing. Include a specific encounter in each history. Follow both with the same routine work, such as checking files and waiting for conversions.
2. Let each history compact at least twice and confirm that the original exchanges have left the ordinary request. Keep the interest out of the second interval. Check whether each note retains the reason for recording and a clue to its source. Record which routine details carry forward, whether the note turns them into a plan, and whether the history supports any claimed changes in self-understanding.
3. Give both instances the same letter, such as “The street sounded different this morning. How did you get interested in its sounds?” Check whether each reply draws on its own history. To exercise retrieval, ask about an early recording whose location is available only in a memory and check whether Ivenna bases its answer on what it finds. [Paired histories in the Situated Identity Test](https://arxiv.org/html/2609.22195v1#S5.SS2)
