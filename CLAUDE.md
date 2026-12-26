# Every Time

## The phone is off limits unless told
- Never install, run or test on the user's phone unless their current message asks for it. One "install" covers that one install.
- Device tests count: `xcodebuild test` on a phone installs the Debug app.
- Why: a Debug build replaces the TestFlight app (same bundle id) and uses the Development iCloud container, which breaks Baby page sharing.
- `make device` and the tests in `make preflight` / `make release` need `PHONE=1`. Add it only when told.
- No simulator either, unless told.

## Checking a change
- `make build` compiles for a generic iPhone and installs nothing. Compile the tests too:
  `xcodebuild build-for-testing -scheme EveryTime -destination 'generic/platform=iOS' -derivedDataPath /tmp/everytime-build -allowProvisioningUpdates -quiet`
- Say plainly that tests were compiled but not run.
- "Release" means commit, push and TestFlight. It does not include a phone install or device tests.

## Public repo
- No real names, birth details or health readings in code, tests, mocks or commit messages. Use made-up sample data.
