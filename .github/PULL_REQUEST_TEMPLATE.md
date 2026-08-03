## Summary

- What changed?
- Why is this change needed?

## Safety impact

- [ ] Source media remains read-only.
- [ ] Destination collision and atomic commit behavior are unchanged or covered by tests.
- [ ] Full destination read-back verification remains required.
- [ ] Recovery, audit, MHL and database compatibility were considered.
- [ ] No personal, production, credential or local-path data is included.

## Validation

- [ ] `swift build --disable-sandbox`
- [ ] `swift test --disable-sandbox`
- [ ] UI changes include a screenshot or recording.
- [ ] Documentation and changelog are updated when needed.

## Additional notes

Describe migrations, new permissions, dependencies, SDK licenses or follow-up work.
