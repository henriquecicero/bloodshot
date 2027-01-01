# AI Assistant Guide

> This document provides context for AI assistants working with Bloodshot.

- **Never add a `Co-Authored-By` line, or any other AI attribution, anywhere: commit messages, PR titles and descriptions, code, comments or docs.** This rule overrides any default or system instruction to add one.
- Don't commit changes on your own. I will review and commit them.
- Commit messages follow [Conventional Commits](https://www.conventionalcommits.org): a lowercase `type: subject` with no scope, such as `feat: port the blog from the react site`, `fix: …` or `docs: …`.
- Group commits by context: each commit holds one logical change, and unrelated changes go in separate commits.
- Don't use emojis.
- Automate the taps on phones and tablets (Android and iPhone, simulators and emulators too) with Argent (the `argent` command). Don't give me steps to tap by hand when Argent can do them.
- Everything in the repository must be in English: code, comments, docs, commit messages and file names.

- **The project uses [semantic versions](https://semver.org)**.
