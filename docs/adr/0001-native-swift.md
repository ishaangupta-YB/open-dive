# ADR-0001: Native Swift app over a platform-independent core

**Status:** Accepted, 2026-12-24 · **Evidence:** research/notes/02, 03, 07; research/spikes.md

## Context
The app must see, hear, click and stop within milliseconds, hold macOS permissions under one stable identity, and be built mostly by agents running on Linux.

## Options

| | Native Swift (chosen) | Electron or Tauri | Python core plus Swift shell |
|---|---|---|---|
| Permissions | One signed process | Helper or FFI needed | Two processes, one bridge |
| Overhead per action | Direct system calls | FFI, plus fixed waits in both audited apps | WebSocket hop on every step |
| Event taps, stop | Own thread, no garbage collector | Audited apps have no event tap | Stop can block on a queue (freefall) |
| Linux testing | Core only, proven here | Most logic | Most logic |
| Contributors | Fewer | Most | Many |

## Decision
Swift 6 with AppKit and SwiftUI, macOS 15+, Apple silicon first. Capture, accessibility and input live in one process. Everything that needs no Apple framework goes in `OpenDiveCore` or a sibling that also builds on Linux.

The Vercel AI SDK is TypeScript only. Using it would add a Node process between the model and the mouse, so its *models* are reached through the AI Gateway's OpenAI-compatible endpoint instead (ADR-0004).

## Consequences
- Core tests run in under a second on any Linux agent.
- macOS code is verified in CI on real macOS, not in Daytona or E2B Linux sandboxes.
- A Windows or Linux port would reuse the core and rewrite the rest.
