# Contributing

IconFit for Mac is early-stage. Bug reports should include the macOS version, app name, icon source format, measured occupancy, and whether the app already had a custom Finder icon.

Before submitting a change:

```sh
swift build
swift test
```

Changes to icon application, restoration, permissions, or backup formats require an explanation of failure handling and a reversible test case.
