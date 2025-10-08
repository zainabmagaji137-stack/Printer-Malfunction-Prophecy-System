Summary

This PR introduces three standalone Clarity contracts powering the Printer-Malfunction-Prophecy-System. Each contract is scoped, simple, and avoids cross-contract calls or traits.

What’s included

- paper-jam-boarding-pass-detector
  - Registers flight schedules and analyzes boarding-pass print attempts
  - Computes stress, severity, and jam likelihood within a configurable window
  - Admin emergency override to clear jams
- ink-cartridge-depletion-timer
  - Tracks cyan levels per printer and simulates depletion exactly at halfway page of a resume job
  - Admin-managed ink levels; deterministic, parameterized “current height”
- offline-status-activation-algorithm
  - Registers printers and documents, toggling printer online/offline status when tax docs print near a deadline
  - Uses explicit heights for deterministic testing

Key notes

- No traits or cross-contract calls
- Parameters avoid reliance on chain state (no direct block-height usage)
- Contracts pass clarinet check

How to test locally

- clarinet check
- For scenario tests, call public functions with explicit height arguments:
  - paper-jam-boarding-pass-detector
    - init, register-flight, analyze-boarding-pass, trigger-jam, clear-jam
  - ink-cartridge-depletion-timer
    - init, set-cyan-level, start-resume-job, print-page
  - offline-status-activation-algorithm
    - init, register-printer, set-deadline, register-document, attempt-print

Checklist

- [x] Contracts compile with clarinet check
- [x] README covers system design and usage
- [x] PR body excludes the PR title text
- [x] Development branch contains contracts; main contains initialization + README
- [x] Clean, minimal implementations with clear types